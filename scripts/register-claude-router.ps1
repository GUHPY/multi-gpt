# register-claude-router.ps1 - Registers or resets Multi-Claude Router (MultiClaude.URL) for claude:// OAuth callbacks.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\register-claude-router.ps1

$ErrorActionPreference = 'Stop'
$root         = Join-Path $env:USERPROFILE '.multi-claude'
$appDir       = Join-Path $root 'app'
$routerScript = Join-Path $appDir 'claude-url-router.ps1'
$sourceScript = Join-Path $PSScriptRoot '..\src\windows\claude-url-router.ps1'

New-Item -ItemType Directory -Force -Path $appDir | Out-Null
if (Test-Path -LiteralPath $sourceScript) {
    Copy-Item -LiteralPath $sourceScript -Destination $routerScript -Force
}
if (-not (Test-Path -LiteralPath $routerScript)) {
    throw "Router script not found: $routerScript"
}

$conhost = Join-Path $env:windir 'System32\conhost.exe'
$psExe   = Join-Path $env:windir 'System32\WindowsPowerShell\v1.0\powershell.exe'
$cmd     = '"{0}" --headless "{1}" -NoProfile -ExecutionPolicy Bypass -File "{2}" "%1"' -f $conhost, $psExe, $routerScript

$firstIco = Get-ChildItem (Join-Path $root 'profiles\*\icon.ico') -ErrorAction SilentlyContinue | Select-Object -First 1
$icon = if ($firstIco) { "$($firstIco.FullName),0" } else { '' }

# Reset stale HKCU\Software\Classes\claude subkeys left by app updates
if (Test-Path 'HKCU:\Software\Classes\claude\shell') { Remove-Item 'HKCU:\Software\Classes\claude\shell' -Recurse -Force }
if (Test-Path 'HKCU:\Software\Classes\claude\OpenWithProgids') { Remove-Item 'HKCU:\Software\Classes\claude\OpenWithProgids' -Recurse -Force }

# Register dedicated ProgID: MultiClaude.URL
New-Item -Path 'HKCU:\Software\Classes\MultiClaude.URL\shell\open\command' -Force | Out-Null
New-Item -Path 'HKCU:\Software\Classes\MultiClaude.URL\Application' -Force | Out-Null
New-Item -Path 'HKCU:\Software\Classes\MultiClaude.URL\DefaultIcon' -Force | Out-Null
Set-ItemProperty -Path 'HKCU:\Software\Classes\MultiClaude.URL' -Name '(default)' -Value 'Multi-Claude Link Router'
Set-ItemProperty -Path 'HKCU:\Software\Classes\MultiClaude.URL' -Name 'URL Protocol' -Value ''
if ($icon) {
    Set-ItemProperty -Path 'HKCU:\Software\Classes\MultiClaude.URL\DefaultIcon' -Name '(default)' -Value $icon
    Set-ItemProperty -Path 'HKCU:\Software\Classes\MultiClaude.URL\Application' -Name 'ApplicationIcon' -Value $icon
}
Set-ItemProperty -Path 'HKCU:\Software\Classes\MultiClaude.URL\Application' -Name 'ApplicationName' -Value 'Multi-Claude Router'
Set-ItemProperty -Path 'HKCU:\Software\Classes\MultiClaude.URL\Application' -Name 'ApplicationDescription' -Value 'Choose which isolated Claude Desktop profile opens claude:// links and OAuth sign-in callbacks'
Set-ItemProperty -Path 'HKCU:\Software\Classes\MultiClaude.URL\shell\open' -Name 'FriendlyAppName' -Value 'Multi-Claude Router'
Set-ItemProperty -Path 'HKCU:\Software\Classes\MultiClaude.URL\shell\open\command' -Name '(default)' -Value $cmd

# Register under HKCU\Software\Classes\claude
New-Item -Path 'HKCU:\Software\Classes\claude\shell\open\command' -Force | Out-Null
Set-ItemProperty -Path 'HKCU:\Software\Classes\claude' -Name '(default)' -Value 'URL:claude'
Set-ItemProperty -Path 'HKCU:\Software\Classes\claude' -Name 'URL Protocol' -Value ''
Set-ItemProperty -Path 'HKCU:\Software\Classes\claude\shell\open\command' -Name '(default)' -Value $cmd
New-Item -Path 'HKCU:\Software\Classes\claude\OpenWithProgids' -Force | Out-Null
New-ItemProperty -Path 'HKCU:\Software\Classes\claude\OpenWithProgids' -Name 'MultiClaude.URL' -PropertyType String -Value '' -Force | Out-Null

# Register app capabilities so it appears in Windows Settings -> Default Apps -> CLAUDE
New-Item -Path 'HKCU:\Software\MultiClaude\Capabilities\URLAssociations' -Force | Out-Null
Set-ItemProperty -Path 'HKCU:\Software\MultiClaude\Capabilities' -Name 'ApplicationName' -Value 'Multi-Claude Router'
Set-ItemProperty -Path 'HKCU:\Software\MultiClaude\Capabilities' -Name 'ApplicationDescription' -Value 'Choose which isolated Claude Desktop profile opens claude:// links and OAuth sign-in callbacks'
if ($icon) { Set-ItemProperty -Path 'HKCU:\Software\MultiClaude\Capabilities' -Name 'ApplicationIcon' -Value $icon }
Set-ItemProperty -Path 'HKCU:\Software\MultiClaude\Capabilities\URLAssociations' -Name 'claude' -Value 'MultiClaude.URL'
New-Item -Path 'HKCU:\Software\RegisteredApplications' -Force | Out-Null
Set-ItemProperty -Path 'HKCU:\Software\RegisteredApplications' -Name 'MultiClaude' -Value 'Software\MultiClaude\Capabilities'

# Notify Windows Shell & inspect resolved association
Add-Type @"
using System;
using System.Runtime.InteropServices;
using System.Text;
public class AssocClaudeReset {
  [DllImport("shell32.dll")] public static extern void SHChangeNotify(int wEventId, uint uFlags, IntPtr dwItem1, IntPtr dwItem2);
  [DllImport("Shlwapi.dll", CharSet = CharSet.Unicode)]
  static extern uint AssocQueryString(uint flags, uint str, string pszAssoc, string pszExtra, StringBuilder pszOut, ref uint pcchOut);
  public static string Get(uint strType, string assoc) {
    uint len = 1024;
    var sb = new StringBuilder((int)len);
    AssocQueryString(0, strType, assoc, "open", sb, ref len);
    return sb.ToString();
  }
}
"@
[AssocClaudeReset]::SHChangeNotify(0x08000000, 0, [IntPtr]::Zero, [IntPtr]::Zero)
$progId = [AssocClaudeReset]::Get(20, 'claude')
$cmdOut = [AssocClaudeReset]::Get(1, 'claude')

Write-Host ''
Write-Host '  Multi-Claude Router registered for claude://.' -ForegroundColor Green
Write-Host "  Resolved ProgId:  $progId"
Write-Host "  Resolved Command: $cmdOut"
if ($progId -ne 'MultiClaude.URL') {
    Write-Host '  Next step (Windows 11): Win+R -> ms-settings:defaultapps -> Choose defaults by link type -> CLAUDE -> Multi-Claude Router -> Set default.' -ForegroundColor Yellow
}
