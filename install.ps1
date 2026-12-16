# install.ps1 - Installs multi-gpt from this repository into %USERPROFILE%\.multi-gpt
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1

$ErrorActionPreference = 'Stop'
$Root     = Join-Path $env:USERPROFILE '.multi-gpt'
$AppDir   = Join-Path $Root 'app'
$BinDir   = Join-Path $Root 'bin'
$LocalBin = Join-Path $env:USERPROFILE '.local\bin'
$SrcDir     = Join-Path $PSScriptRoot 'src\windows'
$ScriptsDir = Join-Path $PSScriptRoot 'scripts'

New-Item -ItemType Directory -Force -Path $AppDir, $BinDir | Out-Null

foreach ($f in @('MultiGpt.cs', 'Import-Interop.ps1', 'multi-gpt.ps1', 'codex-url-router.ps1')) {
    Copy-Item -LiteralPath (Join-Path $SrcDir $f) -Destination (Join-Path $AppDir $f) -Force
}
$repairSrc = Join-Path $ScriptsDir 'repair-codex-bundled-plugins.ps1'
if (Test-Path -LiteralPath $repairSrc -PathType Leaf) {
    Copy-Item -LiteralPath $repairSrc -Destination (Join-Path $AppDir 'repair-codex-bundled-plugins.ps1') -Force
}

$scriptPath = Join-Path $AppDir 'multi-gpt.ps1'
$cmdContent = "@echo off`r`npowershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$scriptPath`" %*`r`n"
[IO.File]::WriteAllText((Join-Path $BinDir 'multi-gpt.cmd'), $cmdContent, [Text.Encoding]::ASCII)

if (Test-Path -LiteralPath $LocalBin -PathType Container) {
    [IO.File]::WriteAllText((Join-Path $LocalBin 'multi-gpt.cmd'), $cmdContent, [Text.Encoding]::ASCII)
}

# Add ~/.multi-gpt/bin to user PATH (idempotent, without expanding %VARIABLES%)
& (Join-Path $AppDir 'Import-Interop.ps1')
$pathEntries = @([MultiGpt.UserPath]::Get())
$hasBin = $pathEntries | Where-Object { [Environment]::ExpandEnvironmentVariables($_).TrimEnd('\') -ieq $BinDir }
if (-not $hasBin) {
    [MultiGpt.UserPath]::Set([string[]]($pathEntries + $BinDir))
}

Write-Host ''
Write-Host '  multi-gpt installed.' -ForegroundColor Green
Write-Host "  App: $AppDir"
Write-Host "  Bin: $BinDir"
Write-Host '  Next: multi-gpt add <name> --color <hex>'
Write-Host '  Optional OAuth routers:'
Write-Host '    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\register-codex-router.ps1'
Write-Host '    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\register-claude-router.ps1'
Write-Host ''
