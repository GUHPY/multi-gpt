# codex-url-router.ps1 - Dynamically routes codex:// links & callbacks to any configured multi-gpt profile.
param(
    [Parameter(Position = 0)]
    [string]$Url
)

$ErrorActionPreference = 'Stop'
if (-not $Url) { exit 0 }

$LocalAppData = [Environment]::GetFolderPath('LocalApplicationData')
$GptAlias     = Join-Path $LocalAppData 'Microsoft\WindowsApps\chatgpt-desktop.exe'
$Root         = Join-Path $env:USERPROFILE '.multi-gpt'
$LogFile      = Join-Path $Root 'url-router.log'

function Write-RouterLog([string]$msg) {
    try {
        if ((Test-Path $LogFile) -and (Get-Item $LogFile).Length -gt 128KB) { Remove-Item $LogFile -Force -ErrorAction SilentlyContinue }
        Add-Content -LiteralPath $LogFile -Value ('{0:yyyy-MM-dd HH:mm:ss} {1}' -f (Get-Date), $msg)
    } catch {}
}

$safeUrlLog = if ($Url.Length -gt 80) { $Url.Substring(0, 80) + '...' } else { $Url }
Write-RouterLog "Incoming URL: $safeUrlLog"

# Load all configured profiles dynamically from ~/.multi-gpt/profiles/*/profile.json
$targets = New-Object System.Collections.ArrayList
[void]$targets.Add(@{
    Id       = 'default'
    Label    = 'ChatGPT (Default)'
    Hex      = '#3143FF'
    WebDir   = $null
    CodexDir = $null
})

$profileDirs = @(Get-ChildItem (Join-Path $Root 'profiles') -Directory -ErrorAction SilentlyContinue | Sort-Object Name)
foreach ($pd in $profileDirs) {
    $name     = $pd.Name
    $metaFile = Join-Path $pd.FullName 'profile.json'
    $meta     = $null
    if (Test-Path -LiteralPath $metaFile -PathType Leaf) {
        try { $meta = Get-Content -LiteralPath $metaFile -Raw | ConvertFrom-Json } catch {}
    }
    $dataDir  = if ($meta -and $meta.dataDir)     { [string]$meta.dataDir }     else { Join-Path $Root "data\ChatGPT-$name" }
    $webDir   = if ($meta -and $meta.webDir)      { [string]$meta.webDir }      else { Join-Path $dataDir 'web' }
    $codexDir = if ($meta -and $meta.codexDir)    { [string]$meta.codexDir }    else { Join-Path $dataDir '.codex' }
    $label    = if ($meta -and $meta.displayName) { [string]$meta.displayName } else { "ChatGPT ($name)" }
    $hex      = if ($meta -and $meta.color)       { [string]$meta.color }       else { '#3B82F6' }
    if (-not $hex.StartsWith('#')) { $hex = "#$hex" }

    [void]$targets.Add(@{
        Id       = $name
        Label    = $label
        Hex      = $hex
        WebDir   = $webDir
        CodexDir = $codexDir
    })
}

# Detect which ChatGPT Desktop profiles are currently running
$runningProfiles = @{}
try {
    Get-CimInstance Win32_Process -Filter "Name='ChatGPT.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.CommandLine -notmatch '--type=' } |
        ForEach-Object {
            $cmd = [string]$_.CommandLine
            if ($cmd -match '--user-data-dir=(?:"([^"]+)"|(\S+))') {
                $used = "$($Matches[1])$($Matches[2])".TrimEnd('\', '/')
                foreach ($t in $targets) {
                    if ($t.WebDir -and ($used -ieq $t.WebDir.TrimEnd('\', '/'))) {
                        $runningProfiles[$t.Id] = $true
                    }
                }
            } else {
                $runningProfiles['default'] = $true
            }
        }
} catch {}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$rowHeight = 56
$formHeight = [Math]::Min(680, 118 + ($targets.Count * $rowHeight))

$form = New-Object System.Windows.Forms.Form
$form.Text = 'Multi-GPT - Choose account'
$form.Size = New-Object System.Drawing.Size(440, $formHeight)
$form.StartPosition = 'CenterScreen'
$form.FormBorderStyle = 'FixedDialog'
$form.MaximizeBox = $false
$form.MinimizeBox = $false
$form.TopMost = $true
$form.BackColor = [System.Drawing.Color]::FromArgb(24, 24, 27)
$form.ForeColor = [System.Drawing.Color]::FromArgb(244, 244, 245)
$form.KeyPreview = $true

$title = New-Object System.Windows.Forms.Label
$title.Text = 'Which ChatGPT account should open this link?'
$title.Font = New-Object System.Drawing.Font('Segoe UI Semibold', 10.5)
$title.AutoSize = $false
$title.SetBounds(20, 16, 385, 26)
$form.Controls.Add($title)

$panel = New-Object System.Windows.Forms.Panel
$panel.AutoScroll = $true
$panel.SetBounds(16, 48, 396, $formHeight - 108)
$form.Controls.Add($panel)

$script:Chosen = $null
$y = 4
$index = 1
foreach ($t in $targets) {
    $btn = New-Object System.Windows.Forms.Button
    $status = if ($runningProfiles.ContainsKey($t.Id)) { '  [running]' } else { '' }
    $prefix = if ($index -le 9) { "[$index]  " } else { '     ' }
    $btn.Text = "  $prefix$($t.Label)$status"
    $btn.TextAlign = 'MiddleLeft'
    $btn.Font = New-Object System.Drawing.Font('Segoe UI', 9.5, [System.Drawing.FontStyle]::Bold)
    $btn.FlatStyle = 'Flat'
    $btn.FlatAppearance.BorderSize = 2
    $accent = try { [System.Drawing.ColorTranslator]::FromHtml($t.Hex) } catch { [System.Drawing.Color]::FromArgb(59, 130, 246) }
    $btn.FlatAppearance.BorderColor = $accent
    $btn.BackColor = [System.Drawing.Color]::FromArgb(39, 39, 42)
    $btn.ForeColor = [System.Drawing.Color]::White
    $btn.FlatAppearance.MouseOverBackColor = $accent
    $btn.Cursor = [System.Windows.Forms.Cursors]::Hand
    $btn.SetBounds(4, $y, 368, 48)
    $btn.Tag = $t
    $btn.Add_Click({
        param($sender, $e)
        $script:Chosen = $sender.Tag
        $form.Close()
    })
    $panel.Controls.Add($btn)
    $y += $rowHeight
    $index++
}

$maxKey = [Math]::Min(9, $targets.Count)
$hint = New-Object System.Windows.Forms.Label
$hint.Text = "Tip: press 1-$maxKey for quick selection, or Esc to cancel."
$hint.Font = New-Object System.Drawing.Font('Segoe UI', 8.5)
$hint.ForeColor = [System.Drawing.Color]::FromArgb(161, 161, 170)
$hint.SetBounds(20, $formHeight - 54, 385, 20)
$form.Controls.Add($hint)

$form.Add_KeyDown({
    param($sender, $e)
    if ($e.KeyCode -eq 'Escape') { $form.Close(); return }
    $keyName = $e.KeyCode.ToString()
    if ($keyName -match '^(?:D|NumPad)([1-9])$') {
        $n = [int]$Matches[1]
        if ($n -ge 1 -and $n -le $targets.Count) {
            $script:Chosen = $targets[$n - 1]
            $form.Close()
        }
    }
})

$form.Add_Shown({ $form.Activate() })
[void]$form.ShowDialog()

if (-not $script:Chosen) {
    Write-RouterLog 'Cancelled by user'
    exit 0
}

$target = $script:Chosen
Write-RouterLog "Routing to: $($target.Id)"

Get-ChildItem Env: | Where-Object Name -Match '^(CODEX|OPENAI|CHATGPT|OTEL)_' | ForEach-Object {
    Remove-Item -LiteralPath "Env:$($_.Name)" -ErrorAction SilentlyContinue
}

if ($target.WebDir) {
    $env:CODEX_ELECTRON_USER_DATA_PATH = $target.WebDir
    if ($target.CodexDir -and (Test-Path -LiteralPath $target.CodexDir -PathType Container)) {
        $env:CODEX_HOME                = $target.CodexDir
        $env:CODEX_DISABLE_ANALYTICS   = '1'
        $env:OPENAI_TELEMETRY_DISABLED = '1'
        $env:OTEL_SDK_DISABLED         = 'true'
        $env:OTEL_TRACES_EXPORTER      = 'none'
        $env:OTEL_METRICS_EXPORTER     = 'none'
        $env:OTEL_LOGS_EXPORTER        = 'none'
        $env:DO_NOT_TRACK              = '1'
    }
    $launchArgs = '--user-data-dir="{0}" --disable-crash-reporter --no-pings --single-argument "{1}"' -f $target.WebDir, $Url
    Start-Process -FilePath $GptAlias -ArgumentList $launchArgs
} else {
    Start-Process -FilePath $GptAlias -ArgumentList ('--single-argument "{0}"' -f $Url)
}
