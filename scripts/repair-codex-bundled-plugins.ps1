# repair-codex-bundled-plugins.ps1 - Fixes OpenAI.Codex bundled plugin installation on Windows.
#
# Why this is needed:
#   Files inside C:\Program Files\WindowsApps\OpenAI.Codex_* carry the Windows Store EFS Encrypted
#   attribute. When OpenAI.Codex copies app\resources\plugins\openai-bundled via Win32 CopyFileEx,
#   Windows Home / EFS-disabled volumes fail with errno 6000 (ERROR_ENCRYPTION_FAILED), leaving
#   plugins\cache\openai-bundled missing (breaking browser@openai-bundled & codex-app-tools).
#   Reading and writing raw file bytes bypasses the EFS attribute cleanly, allowing codex app-server
#   to register the bundled marketplace and install all bundled plugins.
#
# Usage:
#   powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\repair-codex-bundled-plugins.ps1
#   powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\repair-codex-bundled-plugins.ps1 -Profile work
#   powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\repair-codex-bundled-plugins.ps1 -CodexHome "D:\multi-gpt\data\ChatGPT-work\.codex"

param(
    [string]$Profile,
    [string]$CodexHome,
    [switch]$SkipAgentsRule
)

$ErrorActionPreference = 'Stop'
$Utf8NoBom = New-Object System.Text.UTF8Encoding $false

$pkg = Get-AppxPackage -Name OpenAI.Codex | Select-Object -First 1
if (-not $pkg) { throw 'ChatGPT Desktop (OpenAI.Codex) was not found.' }

$resources  = Join-Path $pkg.InstallLocation 'app\resources'
$codexExe   = Join-Path $resources 'codex.exe'
$srcBundled = Join-Path $resources 'plugins\openai-bundled'
if (-not (Test-Path -LiteralPath $codexExe -PathType Leaf))   { throw "codex.exe not found: $codexExe" }
if (-not (Test-Path -LiteralPath $srcBundled -PathType Container)) { throw "Bundled plugins folder not found: $srcBundled" }

$PluginsToInstall = @('browser', 'codex-app-tools', 'unified-computer-use', 'computer-use', 'chrome', 'deep-research', 'visualize')

$AgentsRule = @'
# Local Codex Desktop Rules

## Built-in Browser Control (Codex Desktop)
- In ChatGPT/Codex Desktop, control the integrated in-app browser and Chrome through Codex's native `node_repl` (`js`) tool using the `browser@openai-bundled` / `chrome@openai-bundled` plugins (and `browser` service in `node_repl`).
- Ignore any synced Claude Desktop / Cowork skills (such as `built-in-browser` or `chrome-browser` under `~/.agents/skills/synced/`) that instruct you to look for `mcp__Claude_Browser__*` or `mcp__claude-in-chrome__*` tools — those tool names belong exclusively to Claude Desktop, not Codex Desktop.
'@

function Copy-TreePlain([string]$SourceDir, [string]$DestDir) {
    if (-not [IO.Directory]::Exists($DestDir)) {
        [void][IO.Directory]::CreateDirectory($DestDir)
    }
    foreach ($file in [IO.Directory]::EnumerateFiles($SourceDir)) {
        $dstFile = Join-Path $DestDir ([IO.Path]::GetFileName($file))
        [IO.File]::WriteAllBytes($dstFile, [IO.File]::ReadAllBytes($file))
    }
    foreach ($sub in [IO.Directory]::EnumerateDirectories($SourceDir)) {
        $dstSub = Join-Path $DestDir ([IO.Path]::GetFileName($sub))
        Copy-TreePlain $sub $dstSub
    }
}

function Send-RpcWait([System.IO.StreamWriter]$stdin, [System.IO.StreamReader]$stdout, [int]$id, [string]$method, [hashtable]$params) {
    $payload = ([ordered]@{ id = $id; method = $method; params = $params } | ConvertTo-Json -Compress -Depth 8)
    $stdin.WriteLine($payload)
    $stdin.Flush()
    $deadline = [DateTime]::UtcNow.AddSeconds(20)
    while ([DateTime]::UtcNow -lt $deadline) {
        $task = $stdout.ReadLineAsync()
        if (-not $task.Wait(1000)) { continue }
        $line = $task.Result
        if ($null -eq $line) { break }
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        try {
            $obj = $line | ConvertFrom-Json
            if ($null -ne $obj.id -and ([int]$obj.id) -eq $id) { return $obj }
        } catch {}
    }
    throw "Timed out waiting for RPC response to $method (id=$id)"
}

function Repair-OneHome([string]$Label, [string]$TargetCodexHome) {
    if (-not (Test-Path -LiteralPath $TargetCodexHome -PathType Container)) {
        Write-Host "  [skip] $Label ($TargetCodexHome not found)" -ForegroundColor Yellow
        return
    }

    $dstBundled = Join-Path $TargetCodexHome '.tmp\bundled-marketplaces\openai-bundled'
    $mktJson    = Join-Path $dstBundled '.agents\plugins\marketplace.json'
    if (Test-Path -LiteralPath $dstBundled) { Remove-Item -LiteralPath $dstBundled -Recurse -Force }
    Copy-TreePlain $srcBundled $dstBundled

    if (-not $SkipAgentsRule) {
        $agentsPath = Join-Path $TargetCodexHome 'AGENTS.md'
        if (Test-Path -LiteralPath $agentsPath -PathType Leaf) {
            $cur = [IO.File]::ReadAllText($agentsPath, [Text.Encoding]::UTF8)
            if ($cur -notmatch 'mcp__Claude_Browser__\*') {
                [IO.File]::WriteAllText($agentsPath, ($cur.TrimEnd() + "`n`n" + $AgentsRule + "`n"), $Utf8NoBom)
            }
        } else {
            [IO.File]::WriteAllText($agentsPath, ($AgentsRule + "`n"), $Utf8NoBom)
        }
    }

    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName               = $codexExe
    $psi.Arguments              = 'app-server'
    $psi.UseShellExecute        = $false
    $psi.RedirectStandardInput  = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError  = $true
    $psi.CreateNoWindow         = $true
    $psi.StandardOutputEncoding = [Text.Encoding]::UTF8
    $psi.EnvironmentVariables['CODEX_HOME'] = $TargetCodexHome

    $proc = [System.Diagnostics.Process]::Start($psi)
    try {
        $null = Send-RpcWait $proc.StandardInput $proc.StandardOutput 1 'initialize' @{
            clientInfo   = @{ name = 'Codex Desktop'; version = [string]$pkg.Version }
            capabilities = @{ experimentalApi = $true }
        }
        $proc.StandardInput.WriteLine('{"method":"initialized","params":{}}')
        $proc.StandardInput.Flush()

        $nextId = 2
        $null = Send-RpcWait $proc.StandardInput $proc.StandardOutput ($nextId++) 'marketplace/add' @{ source = $dstBundled }

        $installedCount = 0
        foreach ($pName in $PluginsToInstall) {
            $res = Send-RpcWait $proc.StandardInput $proc.StandardOutput ($nextId++) 'plugin/install' @{
                marketplacePath = $mktJson
                pluginName      = $pName
            }
            if ($null -eq $res.error) { $installedCount++ }
        }

        $browserCache = Join-Path $TargetCodexHome 'plugins\cache\openai-bundled\browser'
        $hasBrowserSvc = $false
        if (Test-Path -LiteralPath $browserCache -PathType Container) {
            $hit = Get-ChildItem -LiteralPath $browserCache -Recurse -Filter 'browser-service.mjs' -ErrorAction SilentlyContinue | Select-Object -First 1
            $hasBrowserSvc = ($null -ne $hit)
        }

        Write-Host ("  [ok] {0}: {1}/{2} bundled plugins installed | browser-service.mjs={3}" -f $Label, $installedCount, $PluginsToInstall.Count, $hasBrowserSvc) -ForegroundColor Green
    } finally {
        if (-not $proc.HasExited) { try { $proc.Kill() } catch {} }
        $proc.Dispose()
    }
}

$targets = New-Object 'System.Collections.Generic.List[object]'
if ($CodexHome) {
    $targets.Add([PSCustomObject]@{ Label = (Split-Path -Leaf $CodexHome); Home = [IO.Path]::GetFullPath($CodexHome) })
} elseif ($Profile) {
    $metaPath = Join-Path $env:USERPROFILE ".multi-gpt\profiles\$Profile\profile.json"
    $resolved = $null
    if (Test-Path -LiteralPath $metaPath -PathType Leaf) {
        $meta = Get-Content -LiteralPath $metaPath -Raw | ConvertFrom-Json
        if ($meta.codexDir) { $resolved = [string]$meta.codexDir }
        elseif ($meta.dataDir) { $resolved = Join-Path ([string]$meta.dataDir) '.codex' }
    }
    if (-not $resolved) { $resolved = Join-Path $env:USERPROFILE ".multi-gpt\data\ChatGPT-$Profile\.codex" }
    $targets.Add([PSCustomObject]@{ Label = $Profile; Home = $resolved })
} else {
    $targets.Add([PSCustomObject]@{ Label = '(default)'; Home = (Join-Path $env:USERPROFILE '.codex') })
    foreach ($pDir in @(Get-ChildItem -Path (Join-Path $env:USERPROFILE '.multi-gpt\profiles') -Directory -ErrorAction SilentlyContinue)) {
        $pName = $pDir.Name
        $resolved = $null
        $metaPath = Join-Path $pDir.FullName 'profile.json'
        if (Test-Path -LiteralPath $metaPath -PathType Leaf) {
            try {
                $meta = Get-Content -LiteralPath $metaPath -Raw | ConvertFrom-Json
                if ($meta.codexDir) { $resolved = [string]$meta.codexDir }
                elseif ($meta.dataDir) { $resolved = Join-Path ([string]$meta.dataDir) '.codex' }
            } catch {}
        }
        if (-not $resolved) { $resolved = Join-Path $env:USERPROFILE ".multi-gpt\data\ChatGPT-$pName\.codex" }
        $targets.Add([PSCustomObject]@{ Label = $pName; Home = $resolved })
    }
}

Write-Host ''
Write-Host "Repairing OpenAI.Codex ($($pkg.Version)) bundled plugins..." -ForegroundColor Cyan
foreach ($t in $targets) {
    Repair-OneHome $t.Label $t.Home
}
Write-Host ''
Write-Host 'Done. Restart any open ChatGPT Desktop window to pick up the repaired bundled plugins.' -ForegroundColor Cyan
