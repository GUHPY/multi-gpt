# register-codex-router.ps1 - Registers Multi-GPT Router (MultiGPT.URL) for codex:// callbacks
$ErrorActionPreference = 'Stop'
$routerScript = "$env:USERPROFILE\.multi-gpt\app\codex-url-router.ps1"
if (-not (Test-Path -LiteralPath $routerScript)) { throw "Router script not found: $routerScript (run install.ps1 first)" }

$conhost = Join-Path $env:windir 'System32\conhost.exe'
$psExe   = Join-Path $env:windir 'System32\WindowsPowerShell\v1.0\powershell.exe'
$cmd     = '"{0}" --headless "{1}" -NoProfile -ExecutionPolicy Bypass -File "{2}" "%1"' -f $conhost, $psExe, $routerScript

$firstIco = Get-ChildItem "$env:USERPROFILE\.multi-gpt\profiles\*\icon.ico" -ErrorAction SilentlyContinue | Select-Object -First 1
$icon = if ($firstIco) { "$($firstIco.FullName),0" } else { '' }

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
Set-ItemProperty -Path 'HKCU:\Software\Classes\MultiGPT.URL\Application' -Name 'ApplicationDescription' -Value 'Choose which isolated ChatGPT Desktop profile opens codex:// links and sign-in callbacks'
Set-ItemProperty -Path 'HKCU:\Software\Classes\MultiGPT.URL\shell\open' -Name 'FriendlyAppName' -Value 'Multi-GPT Router'
Set-ItemProperty -Path 'HKCU:\Software\Classes\MultiGPT.URL\shell\open\command' -Name '(default)' -Value $cmd

New-Item -Path 'HKCU:\Software\Classes\codex\shell\open\command' -Force | Out-Null
Set-ItemProperty -Path 'HKCU:\Software\Classes\codex\shell\open\command' -Name '(default)' -Value $cmd
New-Item -Path 'HKCU:\Software\Classes\codex\OpenWithProgids' -Force | Out-Null
New-ItemProperty -Path 'HKCU:\Software\Classes\codex\OpenWithProgids' -Name 'MultiGPT.URL' -PropertyType String -Value '' -Force | Out-Null

New-Item -Path 'HKCU:\Software\MultiGPT\Capabilities\URLAssociations' -Force | Out-Null
Set-ItemProperty -Path 'HKCU:\Software\MultiGPT\Capabilities' -Name 'ApplicationName' -Value 'Multi-GPT Router'
Set-ItemProperty -Path 'HKCU:\Software\MultiGPT\Capabilities' -Name 'ApplicationDescription' -Value 'Choose which isolated ChatGPT Desktop profile opens codex:// links and sign-in callbacks'
if ($icon) { Set-ItemProperty -Path 'HKCU:\Software\MultiGPT\Capabilities' -Name 'ApplicationIcon' -Value $icon }
Set-ItemProperty -Path 'HKCU:\Software\MultiGPT\Capabilities\URLAssociations' -Name 'codex' -Value 'MultiGPT.URL'
New-Item -Path 'HKCU:\Software\RegisteredApplications' -Force | Out-Null
Set-ItemProperty -Path 'HKCU:\Software\RegisteredApplications' -Name 'MultiGPT' -Value 'Software\MultiGPT\Capabilities'

Add-Type @"
using System;
using System.Runtime.InteropServices;
public class ShellNotifyGpt {
  [DllImport("shell32.dll")] public static extern void SHChangeNotify(int wEventId, uint uFlags, IntPtr dwItem1, IntPtr dwItem2);
}
"@
[ShellNotifyGpt]::SHChangeNotify(0x08000000, 0, [IntPtr]::Zero, [IntPtr]::Zero)
Write-Host 'Multi-GPT Router registered for codex://. Set as default via ms-settings:defaultapps -> CODEX.' -ForegroundColor Green
