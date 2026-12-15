# claude-url-router.ps1 - Dynamically routes claude:// OAuth & deep links to any configured multi-claude profile.
param(
    [Parameter(Position = 0)]
    [string]$Url
)

$ErrorActionPreference = 'Stop'
if (-not $Url) { exit 0 }

$LocalAppData = [Environment]::GetFolderPath('LocalApplicationData')
$Root         = Join-Path $env:USERPROFILE '.multi-claude'
$LogFile      = Join-Path $Root 'url-router.log'

function Write-RouterLog([string]$msg) {
    try {
        if ((Test-Path $LogFile) -and (Get-Item $LogFile).Length -gt 128KB) { Remove-Item $LogFile -Force -ErrorAction SilentlyContinue }
        Add-Content -LiteralPath $LogFile -Value ('{0:yyyy-MM-dd HH:mm:ss} {1}' -f (Get-Date), $msg)
    } catch {}
}

function Get-ClaudeExecutable {
    $alias = Join-Path $LocalAppData 'Microsoft\WindowsApps\claude-desktop.exe'
    if (Test-Path -LiteralPath $alias) { return $alias }
    $app = Get-ChildItem (Join-Path $LocalAppData 'AnthropicClaude') -Directory -Filter 'app-*' -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '^app-\d+(\.\d+){1,3}$' -and (Test-Path (Join-Path $_.FullName 'claude.exe')) -and -not (Test-Path (Join-Path $_.FullName '.dead')) } |
        Sort-Object { [version]$_.Name.Substring(4) } | Select-Object -Last 1
    if ($app) { return (Join-Path $app.FullName 'claude.exe') }
    throw 'Claude Desktop was not found.'
}

$safeUrlLog = if ($Url.Length -gt 80) { $Url.Substring(0, 80) + '...' } else { $Url }
Write-RouterLog "Incoming URL: $safeUrlLog"

# Load all configured multi-claude profiles dynamically from ~/.multi-claude/profiles/*
$targets = New-Object System.Collections.ArrayList
[void]$targets.Add(@{
    Id      = 'default'
    Label   = 'Claude (Default)'
    Hex     = '#D97757'
    DataDir = $null
    CodeDir = $null
})

$fallbackColors = @('#1F4E8C', '#5B3A8E', '#1F6F43', '#146C6C', '#9B2C2C', '#A0346B', '#4A4F57')
$colorIdx = 0
$profileDirs = @(Get-ChildItem (Join-Path $Root 'profiles') -Directory -ErrorAction SilentlyContinue | Sort-Object Name)
foreach ($pd in $profileDirs) {
    $name     = $pd.Name
    $dataDir  = Join-Path $Root "data\Claude-$name"
    $codeDir  = Join-Path $dataDir '.claude'
    $metaFile = Join-Path $pd.FullName 'profile.json'
    $label    = "Claude $name"
    $hex      = $fallbackColors[$colorIdx % $fallbackColors.Count]
    $colorIdx++

    if (Test-Path -LiteralPath $metaFile -PathType Leaf) {
        try {
            $meta = Get-Content -LiteralPath $metaFile -Raw | ConvertFrom-Json
            if ($meta.displayName) { $label = [string]$meta.displayName }
            if ($meta.color)       { $hex   = [string]$meta.color }
            if ($meta.dataDir)     { $dataDir = [string]$meta.dataDir; $codeDir = Join-Path $dataDir '.claude' }
        } catch {}
    }
    if (-not $hex.StartsWith('#')) { $hex = "#$hex" }

    [void]$targets.Add(@{
        Id      = $name
        Label   = $label
        Hex     = $hex
        DataDir = $dataDir
        CodeDir = $codeDir
    })
}

# Detect which Claude Desktop profiles are currently running
$runningProfiles = @{}
try {
    Get-CimInstance Win32_Process -Filter "Name='Claude.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.ExecutablePath -match '\\WindowsApps\\Claude_|\\AnthropicClaude\\app-[^\\]+\\claude\.exe$' -and $_.CommandLine -notmatch '--type=' } |
        ForEach-Object {
            if ($_.CommandLine -match '--user-data-dir="?[^"]*\\Claude-([A-Za-z0-9_-]+)(?:"|\s|$)') {
                $runningProfiles[$Matches[1]] = $true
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
$form.Text = 'Multi-Claude - Choose account'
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
$title.Text = 'Which Claude account should open this link?'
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
    $accent = try { [System.Drawing.ColorTranslator]::FromHtml($t.Hex) } catch { [System.Drawing.Color]::FromArgb(217, 119, 87) }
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

$claudeExe = Get-ClaudeExecutable
Get-ChildItem Env: | Where-Object Name -Match '^(CLAUDE|ANTHROPIC|OTEL)_' | ForEach-Object {
    Remove-Item -LiteralPath "Env:$($_.Name)" -ErrorAction SilentlyContinue
}

if ($target.DataDir) {
    if ($target.CodeDir -and (Test-Path -LiteralPath $target.CodeDir -PathType Container)) {
        $env:CLAUDE_CONFIG_DIR = $target.CodeDir
    }
    $env:CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC = '1'
    $env:DISABLE_TELEMETRY                        = '1'
    $env:DISABLE_ERROR_REPORTING                  = '1'
    $env:CLAUDE_CODE_DISABLE_FEEDBACK_SURVEY      = '1'
    $env:OTEL_SDK_DISABLED                        = 'true'
    $env:DO_NOT_TRACK                             = '1'
    Start-Process -FilePath $claudeExe -ArgumentList @("--user-data-dir=`"$($target.DataDir)`"", '--', "`"$Url`"")
} else {
    Start-Process -FilePath $claudeExe -ArgumentList @('--', "`"$Url`"")
}
