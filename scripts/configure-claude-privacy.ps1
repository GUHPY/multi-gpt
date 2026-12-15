# configure-claude-privacy.ps1 - Configures maximum telemetry opt-out, optional drive placement,
# existing .claude folder junction linking, and router metadata for a multi-claude profile.
#
# Usage:
#   powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\configure-claude-privacy.ps1 `
#     -Profile <id> [-Color <hex>] [-DisplayName "<name>"] [-Drive <X:>] [-LinkExistingConfigDir "<path>"]

param(
    [Parameter(Mandatory = $true)]
    [string]$Profile,

    [string]$Color,
    [string]$DisplayName,
    [string]$Drive,
    [string]$LinkExistingConfigDir
)

$ErrorActionPreference = 'Stop'
$Utf8NoBom = New-Object System.Text.UTF8Encoding $false
$Root      = Join-Path $env:USERPROFILE '.multi-claude'
$ProfDir   = Join-Path $Root "profiles\$Profile"
$DataDir   = Join-Path $Root "data\Claude-$Profile"

if (-not (Test-Path -LiteralPath $ProfDir -PathType Container)) {
    throw "Profile '$Profile' not found in $ProfDir. Create it first with: multi-claude add $Profile --color <hex> --claude-code own"
}

# 1. Optional secondary drive placement via NTFS junction (keeps multi-claude CLI untouched)
if ($Drive) {
    $d = $Drive.Trim().TrimEnd('\', '/', ':')
    if ($d -notmatch '^[A-Za-z]$') { throw "Invalid drive '$Drive'. Use a drive letter like D or E." }
    $sysDrive = ([string]$env:SystemDrive).TrimEnd(':').ToUpper()
    if ($d.ToUpper() -ne $sysDrive) {
        $driveRoot = "$($d.ToUpper()):\"
        if (-not (Test-Path -LiteralPath $driveRoot -PathType Container)) { throw "Drive '$driveRoot' not found." }
        $targetData = Join-Path $driveRoot "multi-claude\data\Claude-$Profile"
        if (-not (Test-Path -LiteralPath $targetData)) {
            New-Item -ItemType Directory -Force -Path $targetData | Out-Null
        }
        $existing = Get-Item -LiteralPath $DataDir -Force -ErrorAction SilentlyContinue
        if ($existing -and -not ($existing.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            $children = @(Get-ChildItem -LiteralPath $DataDir -Force -ErrorAction SilentlyContinue)
            foreach ($child in $children) {
                Move-Item -LiteralPath $child.FullName -Destination $targetData -Force
            }
            Remove-Item -LiteralPath $DataDir -Force
        }
        if (-not (Test-Path -LiteralPath $DataDir)) {
            New-Item -ItemType Directory -Force -Path (Split-Path $DataDir) | Out-Null
            New-Item -ItemType Junction -Path $DataDir -Target $targetData | Out-Null
        }
        Write-Host "  Data directory linked to $targetData" -ForegroundColor Green
    }
}

$CodeDir = Join-Path $DataDir '.claude'
New-Item -ItemType Directory -Force -Path $DataDir | Out-Null

# 2. Optional junction to an existing Claude Code config folder (preserves history, tokens, and logs)
if ($LinkExistingConfigDir) {
    if (-not (Test-Path -LiteralPath $LinkExistingConfigDir -PathType Container)) {
        throw "Existing Claude config directory not found: $LinkExistingConfigDir"
    }
    $existingCode = Get-Item -LiteralPath $CodeDir -Force -ErrorAction SilentlyContinue
    if ($existingCode) {
        if ($existingCode.Attributes -band [IO.FileAttributes]::ReparsePoint) {
            & (Join-Path $env:windir 'System32\cmd.exe') /d /c ('rd "{0}"' -f $CodeDir) | Out-Null
        } else {
            $items = @(Get-ChildItem -LiteralPath $CodeDir -Force -ErrorAction SilentlyContinue)
            if ($items.Count -gt 0) {
                throw "$CodeDir is not empty ($($items.Count) items). Move or clear it before linking."
            }
            Remove-Item -LiteralPath $CodeDir -Force
        }
    }
    New-Item -ItemType Junction -Path $CodeDir -Target $LinkExistingConfigDir | Out-Null
    Write-Host "  .claude linked via NTFS junction -> $LinkExistingConfigDir" -ForegroundColor Green
} else {
    New-Item -ItemType Directory -Force -Path $CodeDir | Out-Null
}

# 3. Merge maximum telemetry/analytics opt-out into <CodeDir>\settings.json (non-destructive)
$settingsPath = Join-Path $CodeDir 'settings.json'
$settings = [ordered]@{}
if (Test-Path -LiteralPath $settingsPath -PathType Leaf) {
    $parsed = Get-Content -LiteralPath $settingsPath -Raw | ConvertFrom-Json
    foreach ($prop in $parsed.PSObject.Properties) { $settings[$prop.Name] = $prop.Value }
}

$envMap = [ordered]@{}
if ($settings.Contains('env') -and $null -ne $settings['env']) {
    foreach ($prop in $settings['env'].PSObject.Properties) { $envMap[$prop.Name] = $prop.Value }
}

$privacyEnv = [ordered]@{
    CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC = '1'
    DISABLE_TELEMETRY                        = '1'
    DISABLE_ERROR_REPORTING                  = '1'
    DISABLE_BUG_COMMAND                      = '1'
    CLAUDE_CODE_DISABLE_FEEDBACK_SURVEY      = '1'
    CLAUDE_CODE_SEND_FEEDBACK                = '0'
    OTEL_SDK_DISABLED                        = 'true'
    DO_NOT_TRACK                             = '1'
}
foreach ($k in $privacyEnv.Keys) { $envMap[$k] = $privacyEnv[$k] }
$settings['env'] = $envMap

$json = ($settings | ConvertTo-Json -Depth 16) + "`n"
[IO.File]::WriteAllText($settingsPath, $json, $Utf8NoBom)
Write-Host "  Privacy & telemetry opt-out written to $settingsPath" -ForegroundColor Green

# 4. Save profile.json metadata for claude-url-router.ps1
$metaPath = Join-Path $ProfDir 'profile.json'
$meta = [ordered]@{
    name        = $Profile
    displayName = if ($DisplayName) { $DisplayName.Trim() } else { "Claude $Profile" }
    color       = if ($Color) { '#' + $Color.TrimStart('#').ToUpper() } else { '#5B3A8E' }
    dataDir     = $DataDir
}
[IO.File]::WriteAllText($metaPath, (($meta | ConvertTo-Json) + "`n"), $Utf8NoBom)
Write-Host "  Router metadata saved to $metaPath" -ForegroundColor Green
