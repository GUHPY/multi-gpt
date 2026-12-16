# multi-gpt for Windows - run isolated ChatGPT Desktop + Codex CLI accounts side by side.
#
# Each profile gets:
#   - its own Chromium --user-data-dir + CODEX_ELECTRON_USER_DATA_PATH (outside AppData to avoid MSIX virtualization)
#   - its own isolated CODEX_HOME (.codex) with file-backed auth (cli_auth_credentials_store = "file")
#   - [windows] sandbox = "unelevated" preconfigured (UTF-8 without BOM)
#   - telemetry / analytics / OTEL / feedback disabled in config.toml + env vars + launch flags
#   - custom display name, custom hex badge icon, optional install drive/root, separate taskbar AppUserModelID,
#     Start menu shortcut, and simultaneous terminal launcher `codex-<name>` / `multi-gpt codex <name>`

$ErrorActionPreference = 'Stop'
$Version = '1.3.0'
$Root    = Join-Path $env:USERPROFILE '.multi-gpt'
$LocalAppData = [Environment]::GetFolderPath('LocalApplicationData')
$ReservedByWindows = @('CON', 'PRN', 'AUX', 'NUL') + (1..9 | ForEach-Object { "COM$_"; "LPT$_" })
$Palette = [ordered]@{
    red = '990F0F'; magenta = '990F84'; blue = '140F99'; gold = 'CCAD00'
    green = '1F6F43'; purple = '5B3A8E'; teal = '146C6C'; gray = '4A4F57'
}
$NotFound = 'ChatGPT Desktop (OpenAI.Codex) was not found.'
$Utf8NoBom = New-Object System.Text.UTF8Encoding $false

function Say([string]$text, [string]$color) { if ($color) { Write-Host $text -ForegroundColor $color } else { Write-Host $text } }
function Fail([string]$text, [int]$code = 1) { [Console]::Error.WriteLine($text); exit $code }

$Usage = @"
multi-gpt $Version - isolated ChatGPT Desktop + Codex CLI accounts side by side

  multi-gpt add <id> [--color <hex>] [--display-name "<name>"] [--drive <X:>] [--data-root "<dir>"] [--link-codex-home "<dir>"]
                                              create or update profile: Start menu shortcut + codex-<id>
  multi-gpt list                              installed profiles, running state, auth state and paths
  multi-gpt open <id>                         open profile (what its Start menu shortcut runs)
  multi-gpt codex <id> [codex arguments]      run Codex CLI in this terminal on the profile's isolated CODEX_HOME
  multi-gpt repair-plugins [id]               repair & verify OpenAI.Codex bundled plugins (browser/app-tools) globally or for <id>
  multi-gpt verify-plugins [id]               verify bundled plugins (browser-service.mjs, codex-app-tools, AGENTS.md) without changes
  multi-gpt remove <id>                       remove shortcut & terminal shims (keeps sign-in data)
  multi-gpt doctor                            check this PC, profiles, bundled plugins and open windows
"@

# --- arguments ---------------------------------------------------------------------------------------
$Command = $null; $Name = $null; $Color = 'blue'; $ColorGiven = $false
$DisplayNameArg = $null; $DriveArg = $null; $DataRootArg = $null; $LinkCodexHomeArg = $null; $Rest = @()

for ($i = 0; $i -lt $args.Count; $i++) {
    if ($Command -eq 'codex' -and $Name) { $Rest = @($args[$i..($args.Count - 1)]); break }
    switch -Regex ([string]$args[$i]) {
        '^(-c|--color)$'          { if ($i + 1 -ge $args.Count) { Fail '--color needs a value.' 64 }; $Color = [string]$args[++$i]; $ColorGiven = $true; break }
        '^(-n|--display-name)$'   { if ($i + 1 -ge $args.Count) { Fail '--display-name needs a value.' 64 }; $DisplayNameArg = [string]$args[++$i]; break }
        '^(-d|--drive)$'          { if ($i + 1 -ge $args.Count) { Fail '--drive needs a drive letter (e.g. D or D:).' 64 }; $DriveArg = [string]$args[++$i]; break }
        '^--data-root$'           { if ($i + 1 -ge $args.Count) { Fail '--data-root needs a directory path.' 64 }; $DataRootArg = [string]$args[++$i]; break }
        '^--link-codex-home$'     { if ($i + 1 -ge $args.Count) { Fail '--link-codex-home needs an existing Codex folder path.' 64 }; $LinkCodexHomeArg = [string]$args[++$i]; break }
        '^(-h|--help)$'        { $Command = 'help'; break }
        '^(-v|--version)$'     { $Command = 'version'; break }
        '^-'                   { Fail "Unknown option '$_'.`n`n$Usage" 64 }
        default {
            if (-not $Command) { $Command = $_.ToLower() }
            elseif (-not $Name) { $Name = $_ }
            else { Fail "Unexpected argument '$_'.`n`n$Usage" 64 }
        }
    }
}

# --- helpers -----------------------------------------------------------------------------------------
function Assert-Name {
    if ($Name -notmatch '^[A-Za-z0-9_-]{1,32}$') { Fail 'Profile id: letters, digits, dashes or underscores, up to 32 characters (e.g. work, personal, team).' 64 }
    if ($Name.ToUpper() -in $ReservedByWindows) { Fail "The name '$Name' is reserved by Windows." 64 }
    $existing = Get-ProfileName | Where-Object { $_ -eq $Name }
    if ($existing) { $script:Name = $existing }
}

function Get-ProfileDir([string]$n) { Join-Path $Root "profiles\$n" }
function Get-ProfileName            { @(Get-ChildItem (Join-Path $Root 'profiles') -Directory -ErrorAction SilentlyContinue | ForEach-Object Name) }

function Get-ProfileMeta([string]$n) {
    $file = Join-Path (Get-ProfileDir $n) 'profile.json'
    if (Test-Path -LiteralPath $file -PathType Leaf) {
        try { return (Get-Content -LiteralPath $file -Raw | ConvertFrom-Json) } catch {}
    }
    $null
}

function Get-DataDir([string]$n) {
    $meta = Get-ProfileMeta $n
    if ($meta -and $meta.dataDir) { return [string]$meta.dataDir }
    Join-Path $Root "data\ChatGPT-$n"
}
function Get-WebDir([string]$n)   { Join-Path (Get-DataDir $n) 'web' }
function Get-CodexDir([string]$n) { Join-Path (Get-DataDir $n) '.codex' }

function Get-DisplayName([string]$n) {
    $meta = Get-ProfileMeta $n
    if ($meta -and $meta.displayName) { return [string]$meta.displayName }
    "ChatGPT ($n)"
}

function Get-SafeFileName([string]$text) {
    $clean = $text.Trim()
    foreach ($ch in [IO.Path]::GetInvalidFileNameChars()) {
        $clean = $clean.Replace([string]$ch, '-')
    }
    if (-not $clean) { Fail 'Display name cannot be empty.' 64 }
    $clean
}

function Get-Shortcut([string]$n) {
    $meta = Get-ProfileMeta $n
    if ($meta -and $meta.shortcut) { return [string]$meta.shortcut }
    Join-Path ([Environment]::GetFolderPath('Programs')) "$(Get-SafeFileName (Get-DisplayName $n)).lnk"
}

function Resolve-TargetDataDir([string]$n) {
    if ($DataRootArg) {
        return Join-Path ($DataRootArg.Trim().TrimEnd('\', '/')) "ChatGPT-$n"
    }
    if ($DriveArg) {
        $d = $DriveArg.Trim().TrimEnd('\', '/', ':')
        if ($d -notmatch '^[A-Za-z]$') { Fail "Invalid drive '$DriveArg'. Use a drive letter like C, D or E." 64 }
        $driveRoot = "$($d.ToUpper()):\"
        if (-not (Test-Path -LiteralPath $driveRoot -PathType Container)) { Fail "Drive '$driveRoot' was not found on this PC." 64 }
        $sysDrive = ([string]$env:SystemDrive).TrimEnd(':').ToUpper()
        if ($d.ToUpper() -eq $sysDrive) {
            return Join-Path $Root "data\ChatGPT-$n"
        }
        return Join-Path $driveRoot "multi-gpt\data\ChatGPT-$n"
    }
    Get-DataDir $n
}

function Get-CodexShim([string]$n) { Join-Path $Root "bin\codex-$($n.ToLower()).cmd" }

function Get-GptPackage {
    if (-not $script:GptPackage) {
        $script:GptPackage = Get-AppxPackage -Name 'OpenAI.Codex' -ErrorAction SilentlyContinue | Select-Object -First 1
    }
    $script:GptPackage
}

function Get-GptInstall {
    $package = Get-GptPackage
    $alias   = Join-Path $LocalAppData 'Microsoft\WindowsApps\chatgpt-desktop.exe'
    if ($package -and (Test-Path $alias)) {
        $logo = Join-Path $package.InstallLocation 'assets\Square44x44Logo.targetsize-256_altform-unplated.png'
        if (-not (Test-Path $logo)) { $logo = Join-Path $package.InstallLocation 'assets\icon.png' }
        return [pscustomobject]@{
            Version    = [string]$package.Version
            Executable = $alias
            Logo       = $logo
            InstallDir = $package.InstallLocation
        }
    }
}

function Import-Interop {
    if ($ExecutionContext.SessionState.LanguageMode -ne 'FullLanguage') {
        Fail "PowerShell runs in $($ExecutionContext.SessionState.LanguageMode) mode here."
    }
    try { & (Join-Path $PSScriptRoot 'Import-Interop.ps1') }
    catch { Fail "Could not load multi-gpt Windows helpers: $($_.Exception.Message)" }
}

function Assert-NotPackaged {
    if ([MultiGpt.Package]::IsPackaged()) { Fail 'Run this from a regular terminal: this one runs inside an app package.' 3 }
}

function Set-IsolatedPrivacyEnv([string]$codexDir, [string]$webDir = $null) {
    # Drop inherited Codex/OpenAI/ChatGPT/OTEL variables so profiles never bleed into each other
    Get-ChildItem Env: | Where-Object Name -Match '^(CODEX|OPENAI|CHATGPT|OTEL)_' | ForEach-Object {
        Remove-Item -LiteralPath "Env:$($_.Name)" -ErrorAction SilentlyContinue
    }
    $env:CODEX_HOME = $codexDir
    if ($webDir) {
        # Mandatory: OpenAI.Codex overrides app.setPath("userData") to %APPDATA%\Codex unless this env var is set
        $env:CODEX_ELECTRON_USER_DATA_PATH = $webDir
    }
    $env:CODEX_DISABLE_ANALYTICS   = '1'
    $env:OPENAI_TELEMETRY_DISABLED = '1'
    $env:OTEL_SDK_DISABLED         = 'true'
    $env:OTEL_TRACES_EXPORTER      = 'none'
    $env:OTEL_METRICS_EXPORTER     = 'none'
    $env:OTEL_LOGS_EXPORTER        = 'none'
    $env:DO_NOT_TRACK              = '1'
}

function Initialize-CodexProfile([string]$n) {
    $dataDir  = Get-DataDir $n
    $webDir   = Get-WebDir $n
    $codexDir = Get-CodexDir $n
    New-Item -ItemType Directory -Path $dataDir, $webDir -Force | Out-Null

    if ($LinkCodexHomeArg) {
        $target = [IO.Path]::GetFullPath($LinkCodexHomeArg.Trim())
        if (-not (Test-Path -LiteralPath $target -PathType Container)) {
            Fail "Existing Codex directory not found: $target"
        }
        $existingCodex = Get-Item -LiteralPath $codexDir -Force -ErrorAction SilentlyContinue
        if ($existingCodex) {
            if ($existingCodex.Attributes -band [IO.FileAttributes]::ReparsePoint) {
                & (Join-Path $env:windir 'System32\cmd.exe') /d /c ('rd "{0}"' -f $codexDir) | Out-Null
            } else {
                $items = @(Get-ChildItem -LiteralPath $codexDir -Force -ErrorAction SilentlyContinue)
                if ($items.Count -gt 0) {
                    Fail "$codexDir is not empty ($($items.Count) items). Clear or back it up before linking."
                }
                Remove-Item -LiteralPath $codexDir -Force
            }
        }
        New-Item -ItemType Junction -Path $codexDir -Target $target | Out-Null
        Say "  CODEX_HOME linked via NTFS junction -> $target" Green
    } else {
        New-Item -ItemType Directory -Path $codexDir -Force | Out-Null
    }

    $cfg = Join-Path $codexDir 'config.toml'
    if (-not (Test-Path -LiteralPath $cfg)) {
        $toml = @'
# Isolated profile configuration managed by multi-gpt
# Keeps auth strictly per-profile (file-backed) so multiple Codex terminals & apps run simultaneously.
cli_auth_credentials_store = "file"
mcp_oauth_credentials_store = "file"

[windows]
sandbox = "unelevated"

[analytics]
enabled = false

[feedback]
enabled = false

[otel]
log_user_prompt = false
exporter = "none"
trace_exporter = "none"
metrics_exporter = "none"
'@
        # Must be UTF-8 WITHOUT BOM: Electron's JS TOML parser rejects UTF-8 BOM (EF BB BF)
        [IO.File]::WriteAllText($cfg, ($toml + "`n"), $Utf8NoBom)
    }

    # Prevent synced Claude Desktop Cowork browser skills from misleading Codex into looking for mcp__Claude_Browser__*
    $agentsMd = Join-Path $codexDir 'AGENTS.md'
    if (-not (Test-Path -LiteralPath $agentsMd)) {
        $agentsRule = @'
# Local Codex Desktop Rules

## Built-in Browser Control (Codex Desktop)
- In ChatGPT/Codex Desktop, control the integrated in-app browser and Chrome through Codex's native `node_repl` (`js`) tool using the `browser@openai-bundled` / `chrome@openai-bundled` plugins (and `browser` service in `node_repl`).
- Ignore any synced Claude Desktop / Cowork skills (such as `built-in-browser` or `chrome-browser` under `~/.agents/skills/synced/`) that instruct you to look for `mcp__Claude_Browser__*` or `mcp__claude-in-chrome__*` tools — those tool names belong exclusively to Claude Desktop, not Codex Desktop.
'@
        [IO.File]::WriteAllText($agentsMd, ($agentsRule + "`n"), $Utf8NoBom)
    }
}

function Get-GptMainProcess {
    @(Get-CimInstance Win32_Process -Filter "Name='ChatGPT.exe'" |
        Where-Object { $_.CommandLine -notmatch '--type=' })
}

function Get-ProfileOf($process) {
    $cmd = [string]$process.CommandLine
    if ($cmd -match '--user-data-dir=(?:"([^"]+)"|(\S+))') {
        $used = "$($Matches[1])$($Matches[2])".TrimEnd('\', '/')
        foreach ($p in Get-ProfileName) {
            $expected = (Get-WebDir $p).TrimEnd('\', '/')
            if ($used -ieq $expected) { return $p }
        }
        if ($used -match '\\ChatGPT-([A-Za-z0-9_-]+)(?:\\web)?$') { return $Matches[1] }
    }
    '(default)'
}

function Get-OpenArgument([string]$n) {
    $powershell = Join-Path $env:windir 'System32\WindowsPowerShell\v1.0\powershell.exe'
    '--headless "{0}" -NoProfile -ExecutionPolicy Bypass -File "{1}" open {2}' -f $powershell, $PSCommandPath, $n
}

# --- commands ----------------------------------------------------------------------------------------
function Invoke-Add {
    Assert-Name
    $existingMeta = Get-ProfileMeta $Name
    if (-not $ColorGiven -and $existingMeta -and $existingMeta.color) {
        $Color = [string]$existingMeta.color
    }
    $hex = if ($Palette.Contains($Color.ToLower())) { $Palette[$Color.ToLower()] } else { $Color.TrimStart('#') }
    if ($hex -notmatch '^[0-9A-Fa-f]{6}$') { Fail "Unknown color '$Color'. Use a 6-digit hex value like 990f0f." 64 }

    $install = Get-GptInstall
    if (-not $install) { Fail $NotFound }
    if (-not (Test-Path $install.Logo)) { Fail "ChatGPT logo was not found: $($install.Logo)" }

    Import-Interop
    Assert-NotPackaged

    $oldShortcut = if ($existingMeta -and $existingMeta.shortcut) { [string]$existingMeta.shortcut } else { $null }
    $display     = if ($DisplayNameArg) { $DisplayNameArg.Trim() } elseif ($existingMeta -and $existingMeta.displayName) { [string]$existingMeta.displayName } else { "ChatGPT ($Name)" }
    $dataDir     = Resolve-TargetDataDir $Name
    $webDir      = Join-Path $dataDir 'web'
    $codexDir    = Join-Path $dataDir '.codex'
    $dir         = Get-ProfileDir $Name
    $shortcut    = Join-Path ([Environment]::GetFolderPath('Programs')) "$(Get-SafeFileName $display).lnk"

    New-Item -ItemType Directory -Path $dir, (Join-Path $Root 'bin') -Force | Out-Null

    # Record profile metadata (UTF-8 without BOM) so open/codex/list/router resolve custom paths and labels
    $metaJson = ([ordered]@{
        name        = $Name
        displayName = $display
        color       = "#$($hex.ToUpper())"
        dataDir     = $dataDir
        webDir      = $webDir
        codexDir    = $codexDir
        shortcut    = $shortcut
    } | ConvertTo-Json)
    [IO.File]::WriteAllText((Join-Path $dir 'profile.json'), ($metaJson + "`n"), $Utf8NoBom)

    # Render rounded colored badge with official white ChatGPT glyph
    $rgb  = [Convert]::ToInt32($hex, 16)
    $bg   = [Drawing.Color]::FromArgb(($rgb -shr 16) -band 255, ($rgb -shr 8) -band 255, $rgb -band 255)
    $icon = [MultiGpt.Icon]::RenderBadge($install.Logo, $bg)
    $ico  = Join-Path $dir 'icon.ico'
    [MultiGpt.Icon]::SaveIco($icon, $ico)
    $icon.Save((Join-Path $dir 'icon.png'), [Drawing.Imaging.ImageFormat]::Png)
    $icon.Dispose()

    # Create isolated web + .codex folders and privacy/file-auth/unelevated config.toml + AGENTS.md rule
    Initialize-CodexProfile $Name

    # Automatically materialize & verify openai-bundled plugins if missing (prevents WindowsApps EFS errno 6000)
    $repairScript = Join-Path $PSScriptRoot 'repair-codex-bundled-plugins.ps1'
    $browserCache = Join-Path $codexDir 'plugins\cache\openai-bundled\browser'
    $hasBrowserSvc = (Test-Path -LiteralPath $browserCache -PathType Container) -and ($null -ne (Get-ChildItem -LiteralPath $browserCache -Recurse -Filter 'browser-service.mjs' -ErrorAction SilentlyContinue | Select-Object -First 1))
    if ((-not $hasBrowserSvc) -and (Test-Path -LiteralPath $repairScript -PathType Leaf)) {
        try {
            & $repairScript -Profile $Name
        } catch {
            Say "  Warning: bundled plugin auto-repair did not complete ($($_.Exception.Message)). Run: multi-gpt repair-plugins $Name" Yellow
        }
    }

    # Remove old Start menu shortcut if displayName changed
    if ($oldShortcut -and ($oldShortcut -ine $shortcut) -and (Test-Path -LiteralPath $oldShortcut)) {
        Remove-Item -LiteralPath $oldShortcut -Force -ErrorAction SilentlyContinue
    }

    # Create Start menu shortcut with dedicated AppUserModelID
    $link = (New-Object -ComObject WScript.Shell).CreateShortcut($shortcut)
    $link.TargetPath   = Join-Path $env:windir 'System32\conhost.exe'
    $link.Arguments    = Get-OpenArgument $Name
    $link.IconLocation = "$ico,0"
    $link.Description  = "$display (isolated profile)"
    $link.WindowStyle  = 7
    $link.Save()
    [MultiGpt.Shortcut]::SetId($shortcut, "MultiGPT.$Name")
    if ([MultiGpt.Shortcut]::GetId($shortcut) -ne "MultiGPT.$Name") { Fail "Could not set taskbar ID on $shortcut" }

    # Create convenient terminal wrapper `codex-<id>` in ~/.multi-gpt/bin and ~/.local/bin (if present)
    $shimContent = "@echo off`r`npowershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" codex $Name %*`r`n"
    [IO.File]::WriteAllText((Get-CodexShim $Name), $shimContent, [Text.Encoding]::ASCII)
    $localBin = Join-Path $env:USERPROFILE '.local\bin'
    if (Test-Path -LiteralPath $localBin -PathType Container) {
        [IO.File]::WriteAllText((Join-Path $localBin "codex-$($Name.ToLower()).cmd"), $shimContent, [Text.Encoding]::ASCII)
    }

    Say "  $display (#$($hex.ToUpper())) is ready." Green
    Say "  Shortcut:   $shortcut"
    Say "  Web data:   $webDir"
    Say "  CODEX_HOME: $codexDir"
    Say "  Terminal:   codex-$($Name.ToLower())  (or: multi-gpt codex $Name)"
}

function Invoke-List {
    $profiles = Get-ProfileName
    if (-not $profiles) { Say 'No profiles yet. Add one with: multi-gpt add <id> --color <hex>'; return }
    $running = @(Get-GptMainProcess | ForEach-Object { Get-ProfileOf $_ })
    foreach ($p in $profiles) {
        $codexDir = Get-CodexDir $p
        $auth = if (Test-Path (Join-Path $codexDir 'auth.json')) { 'auth:ok' } else { 'auth:pending' }
        $state = if ($running -contains $p) { 'running' } else { 'stopped' }
        $disp = Get-DisplayName $p
        Say ('{0,-14} {1,-9} {2,-14} {3,-28} {4}' -f $p, $state, $auth, $disp, (Get-DataDir $p))
    }
}

function Invoke-Remove {
    Assert-Name
    $dir = Get-ProfileDir $Name
    if (-not (Test-Path $dir)) { Fail "No profile named '$Name'." }
    Import-Interop
    Assert-NotPackaged
    $display  = Get-DisplayName $Name
    $dataDir  = Get-DataDir $Name
    $shortcut = Get-Shortcut $Name
    if (Test-Path -LiteralPath $shortcut) { Remove-Item -LiteralPath $shortcut -Force }
    $shim = Get-CodexShim $Name
    if (Test-Path -LiteralPath $shim) { Remove-Item -LiteralPath $shim -Force }
    $localShim = Join-Path $env:USERPROFILE ".local\bin\codex-$($Name.ToLower()).cmd"
    if (Test-Path -LiteralPath $localShim) { Remove-Item -LiteralPath $localShim -Force }
    Remove-Item -LiteralPath $dir -Recurse -Force
    Say "Removed $display. Data kept in $dataDir."
}

function Invoke-Codex {
    Assert-Name
    if (-not (Test-Path (Get-ProfileDir $Name))) { Fail "No profile named '$Name'." }
    Initialize-CodexProfile $Name
    $codexDir = Get-CodexDir $Name
    Set-IsolatedPrivacyEnv $codexDir

    # Prefer npm/PATH codex CLI; fall back to bundled Codex binary inside OpenAI.Codex
    $codex = Get-Command codex -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($codex) {
        $ErrorActionPreference = 'Continue'
        & $codex.Source @Rest
        exit $LASTEXITCODE
    }
    $install = Get-GptInstall
    $bundled = if ($install) { Join-Path $install.InstallDir 'app\resources\codex.exe' } else { $null }
    if ($bundled -and (Test-Path $bundled)) {
        $ErrorActionPreference = 'Continue'
        & $bundled @Rest
        exit $LASTEXITCODE
    }
    Fail 'Codex CLI was not found on PATH or inside OpenAI.Codex.'
}

function Invoke-Open {
    Assert-Name
    if (-not (Test-Path (Get-ProfileDir $Name))) { Fail "No profile named '$Name'." }
    $install = Get-GptInstall
    if (-not $install) { Fail $NotFound }

    Initialize-CodexProfile $Name
    $webDir   = Get-WebDir $Name
    $codexDir = Get-CodexDir $Name
    $id       = "MultiGPT.$Name"
    $display  = Get-DisplayName $Name
    $ico      = Join-Path (Get-ProfileDir $Name) 'icon.ico'
    $log      = Join-Path (Get-ProfileDir $Name) 'open.log'
    $relaunch = '"{0}" {1}' -f (Join-Path $env:windir 'System32\conhost.exe'), (Get-OpenArgument $Name)

    function Write-OpenLog([string]$text) {
        if ((Test-Path $log) -and (Get-Item $log).Length -gt 256KB) { Remove-Item $log -Force -ErrorAction SilentlyContinue }
        Add-Content -LiteralPath $log -Value ('{0:yyyy-MM-dd HH:mm:ss} {1}' -f (Get-Date), $text) -ErrorAction SilentlyContinue
    }

    Set-IsolatedPrivacyEnv $codexDir $webDir
    Write-OpenLog "Starting $display | web=$webDir | CODEX_HOME=$codexDir | CODEX_ELECTRON_USER_DATA_PATH=$webDir"

    $launchArgs = '--user-data-dir="{0}" --disable-crash-reporter --no-pings' -f $webDir
    Start-Process -FilePath $install.Executable -ArgumentList $launchArgs

    $isFirst = $false
    $mutex = New-Object System.Threading.Mutex($true, "Local\MultiGPT-$Name", [ref]$isFirst)
    if (-not $isFirst) { return }
    Import-Interop
    try {
        $start = Get-Date; $pids = @(); $started = @{}; $goneSince = $null; $seen = $false
        while ($true) {
            $elapsed = ((Get-Date) - $start).TotalSeconds
            $pids = @($pids | Where-Object {
                $p = Get-Process -Id $_ -ErrorAction SilentlyContinue
                $p -and $p.ProcessName -eq 'ChatGPT' -and $p.StartTime -eq $started[$_]
            })
            if (-not $pids) {
                $pids = @(Get-GptMainProcess | Where-Object { (Get-ProfileOf $_) -eq $Name } | ForEach-Object { [uint32]$_.ProcessId })
                foreach ($procId in $pids) { $started[$procId] = (Get-Process -Id $procId -ErrorAction SilentlyContinue).StartTime }
            }
            if ($pids) {
                $seen = $true; $goneSince = $null
                foreach ($hwnd in [MultiGpt.Window]::Of([uint32[]]$pids)) {
                    try {
                        if ([MultiGpt.Window]::GetId($hwnd) -ne $id) {
                            [MultiGpt.Window]::Tag($hwnd, $id, $relaunch, $display, $ico)
                            Write-OpenLog "tagged window $hwnd"
                        }
                    } catch { Write-OpenLog "tagging window $hwnd failed: $($_.Exception.Message)" }
                }
            } else {
                if (-not $goneSince) { $goneSince = Get-Date }
                $grace = if ($elapsed -lt 60) { 60 } else { 15 }
                if (((Get-Date) - $goneSince).TotalSeconds -gt $grace) {
                    if (-not $seen) { Write-OpenLog 'ChatGPT closed without opening this profile' }
                    break
                }
            }
            Start-Sleep -Milliseconds $(if ($elapsed -lt 30) { 300 } else { 2000 })
        }
    } finally {
        $mutex.ReleaseMutex(); $mutex.Dispose()
    }
}

function Invoke-RepairPlugins([bool]$VerifyOnly = $false) {
    $repairScript = Join-Path $PSScriptRoot 'repair-codex-bundled-plugins.ps1'
    if (-not (Test-Path -LiteralPath $repairScript -PathType Leaf)) {
        Fail "repair-codex-bundled-plugins.ps1 not found in $PSScriptRoot. Re-run install.ps1."
    }
    $params = @{}
    if ($Name) { $params['Profile'] = $Name }
    if ($VerifyOnly) { $params['VerifyOnly'] = $true }
    & $repairScript @params
    exit $LASTEXITCODE
}

function Test-BundledPluginsQuick([string]$CodexDir) {
    if (-not (Test-Path -LiteralPath $CodexDir -PathType Container)) { return 'missing-dir' }
    $bCache = Join-Path $CodexDir 'plugins\cache\openai-bundled\browser'
    $aCache = Join-Path $CodexDir 'plugins\cache\openai-bundled\codex-app-tools'
    $hasBrowser = (Test-Path -LiteralPath $bCache -PathType Container) -and ($null -ne (Get-ChildItem -LiteralPath $bCache -Recurse -Filter 'browser-service.mjs' -ErrorAction SilentlyContinue | Select-Object -First 1))
    $hasAppTools = Test-Path -LiteralPath $aCache -PathType Container
    $agentsPath = Join-Path $CodexDir 'AGENTS.md'
    $hasRule = (Test-Path -LiteralPath $agentsPath -PathType Leaf) -and (([IO.File]::ReadAllText($agentsPath, [Text.Encoding]::UTF8)) -match 'mcp__Claude_Browser__\*')
    if ($hasBrowser -and $hasAppTools -and $hasRule) { return 'ok' }
    $missing = @()
    if (-not $hasBrowser)  { $missing += 'browser' }
    if (-not $hasAppTools) { $missing += 'codex-app-tools' }
    if (-not $hasRule)     { $missing += 'AGENTS.md' }
    return ('MISSING:' + ($missing -join ','))
}

function Invoke-Doctor {
    $install = Get-GptInstall
    Say "multi-gpt $Version"
    Say ('ChatGPT Desktop: ' + $(if ($install) { "$($install.Version) ($($install.Executable))" } else { 'not found' }))
    $codex = Get-Command codex -ErrorAction SilentlyContinue | Select-Object -First 1
    Say ('Codex CLI:       ' + $(if ($codex) { $codex.Source } else { 'not on PATH (will use bundled codex.exe)' }))
    Import-Interop
    Say ('Package context: ' + $(if ([MultiGpt.Package]::IsPackaged()) { 'yes' } else { 'no' }))
    Say ''
    Invoke-List
    Say ''
    Say 'Bundled plugins (in-app browser & app tools):'
    $defStatus = Test-BundledPluginsQuick (Join-Path $env:USERPROFILE '.codex')
    Say ('  {0,-14} {1}' -f '(default)', $defStatus) $(if ($defStatus -eq 'ok') { 'Green' } else { 'Yellow' })
    foreach ($p in Get-ProfileName) {
        $st = Test-BundledPluginsQuick (Get-CodexDir $p)
        Say ('  {0,-14} {1}' -f $p, $st) $(if ($st -eq 'ok') { 'Green' } else { 'Yellow' })
    }
    $windows = foreach ($p in Get-GptMainProcess) {
        foreach ($hwnd in [MultiGpt.Window]::Of([uint32[]]@($p.ProcessId))) {
            $id = try { [MultiGpt.Window]::GetId($hwnd) } catch { "error: $($_.Exception.Message)" }
            '  {0,-14} taskbar id: {1}' -f (Get-ProfileOf $p), $(if ($id) { $id } else { 'ChatGPT default' })
        }
    }
    if ($windows) { Say ''; Say 'Open windows:'; $windows | ForEach-Object { Say $_ } }
}

switch ($Command) {
    'add'            { Invoke-Add }
    'list'           { Invoke-List }
    'open'           { Invoke-Open }
    'codex'          { Invoke-Codex }
    'repair-plugins' { Invoke-RepairPlugins $false }
    'verify-plugins' { Invoke-RepairPlugins $true }
    'remove'         { Invoke-Remove }
    'doctor'         { Invoke-Doctor }
    'version'        { Say "multi-gpt $Version" }
    'help'           { Say $Usage }
    $null            { Say $Usage }
    default          { Fail "Unknown command '$Command'.`n`n$Usage" 64 }
}
