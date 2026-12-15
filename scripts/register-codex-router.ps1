# register-codex-router.ps1 - Registers or resets Multi-GPT Router (MultiGPT.URL) for codex:// OAuth callbacks.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\register-codex-router.ps1

$ErrorActionPreference = 'Stop'
$root         = Join-Path $env:USERPROFILE '.multi-gpt'
$appDir       = Join-Path $root 'app'
$routerScript = Join-Path $appDir 'codex-url-router.ps1'
$sourceScript = Join-Path $PSScriptRoot '..\src\windows\codex-url-router.ps1'

New-Item -ItemType Directory -Force -Path $appDir | Out-Null
if (Test-Path -LiteralPath $sourceScript) {
    Copy-Item -LiteralPath $sourceScript -Destination $routerScript -Force
}
if (-not (Test-Path -LiteralPath $routerScript)) {
    throw "Router script not found: $routerScript (run install.ps1 first)"
}

$conhost = Join-Path $env:windir 'System32\conhost.exe'
$psExe   = Join-Path $env:windir 'System32\WindowsPowerShell\v1.0\powershell.exe'
$cmd     = '"{0}" --headless "{1}" -NoProfile -ExecutionPolicy Bypass -File "{2}" "%1"' -f $conhost, $psExe, $routerScript

$firstIco = Get-ChildItem (Join-Path $root 'profiles\*\icon.ico') -ErrorAction SilentlyContinue | Select-Object -First 1
$icon = if ($firstIco) { "$($firstIco.FullName),0" } else { '' }

# Reset stale HKCU\Software\Classes\codex subkeys left by app updates
if (Test-Path 'HKCU:\Software\Classes\codex\shell') { Remove-Item 'HKCU:\Software\Classes\codex\shell' -Recurse -Force }
if (Test-Path 'HKCU:\Software\Classes\codex\OpenWithProgids') { Remove-Item 'HKCU:\Software\Classes\codex\OpenWithProgids' -Recurse -Force }

New-Item -Path 'HKCU:\Software\Classes\MultiGPT.URL\shell\open\command' -Force | Out-Null
New-Item -Path 'HKCU:\Software\Classes\MultiGPT.URL\Application' -Force | Out-Null
New-Item -Path 'HKCU:\Software\Classes\MultiGPT.URL\DefaultIcon' -Force | Out-Null
Set-ItemProperty -Path 'HKCU:\Software\Classes\MultiGPT.URL' -Name '(default)' -Value 'Multi-GPT Link Router'
Set-ItemProperty -Path 'HKCU:\Software\Classes\MultiGPT.URL' -Name 'URL Protocol' -Value ''
if ($icon) {
    Set-ItemProperty -Path 'HKCU:\Software\Classes\MultiGPT.URL\DefaultIcon' -Name '(default)' -Value $icon
    Set-ItemProperty -Path 'HKCU:\Software\Classes\MultiGPT.URL\Application' -Name 'ApplicationIcon' -Value $icon
}
Set-ItemProperty -Path 'HKCU:\Software\Classes\MultiGPT.URL\Application' -Name 'ApplicationName' -Value 'Multi-GPT Router'
Set-ItemProperty -Path 'HKCU:\Software\Classes\MultiGPT.URL\Application' -Name 'ApplicationDescription' -Value 'Choose which isolated ChatGPT Desktop profile opens codex:// links and OAuth sign-in callbacks'
Set-ItemProperty -Path 'HKCU:\Software\Classes\MultiGPT.URL\shell\open' -Name 'FriendlyAppName' -Value 'Multi-GPT Router'
Set-ItemProperty -Path 'HKCU:\Software\Classes\MultiGPT.URL\shell\open\command' -Name '(default)' -Value $cmd

New-Item -Path 'HKCU:\Software\Classes\codex\shell\open\command' -Force | Out-Null
Set-ItemProperty -Path 'HKCU:\Software\Classes\codex' -Name '(default)' -Value 'URL:codex'
Set-ItemProperty -Path 'HKCU:\Software\Classes\codex' -Name 'URL Protocol' -Value ''
Set-ItemProperty -Path 'HKCU:\Software\Classes\codex\shell\open\command' -Name '(default)' -Value $cmd
New-Item -Path 'HKCU:\Software\Classes\codex\OpenWithProgids' -Force | Out-Null
New-ItemProperty -Path 'HKCU:\Software\Classes\codex\OpenWithProgids' -Name 'MultiGPT.URL' -PropertyType String -Value '' -Force | Out-Null

New-Item -Path 'HKCU:\Software\MultiGPT\Capabilities\URLAssociations' -Force | Out-Null
Set-ItemProperty -Path 'HKCU:\Software\MultiGPT\Capabilities' -Name 'ApplicationName' -Value 'Multi-GPT Router'
Set-ItemProperty -Path 'HKCU:\Software\MultiGPT\Capabilities' -Name 'ApplicationDescription' -Value 'Choose which isolated ChatGPT Desktop profile opens codex:// links and OAuth sign-in callbacks'
if ($icon) { Set-ItemProperty -Path 'HKCU:\Software\MultiGPT\Capabilities' -Name 'ApplicationIcon' -Value $icon }
Set-ItemProperty -Path 'HKCU:\Software\MultiGPT\Capabilities\URLAssociations' -Name 'codex' -Value 'MultiGPT.URL'
New-Item -Path 'HKCU:\Software\RegisteredApplications' -Force | Out-Null
Set-ItemProperty -Path 'HKCU:\Software\RegisteredApplications' -Name 'MultiGPT' -Value 'Software\MultiGPT\Capabilities'

Add-Type @"
using System;
using System.Runtime.InteropServices;
using System.Text;
public class AssocGptReset {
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
[AssocGptReset]::SHChangeNotify(0x08000000, 0, [IntPtr]::Zero, [IntPtr]::Zero)
$progId = [AssocGptReset]::Get(20, 'codex')
$cmdOut = [AssocGptReset]::Get(1, 'codex')

Write-Host ''
Write-Host '  Multi-GPT Router registered for codex://.' -ForegroundColor Green
Write-Host "  Resolved ProgId:  $progId"
Write-Host "  Resolved Command: $cmdOut"
if ($progId -ne 'MultiGPT.URL') {
    Write-Host '  Next step (Windows 11): Win+R -> ms-settings:defaultapps -> Choose defaults by link type -> CODEX -> Multi-GPT Router -> Set default.' -ForegroundColor Yellow
}
