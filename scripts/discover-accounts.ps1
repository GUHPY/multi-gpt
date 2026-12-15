# discover-accounts.ps1 - Fast, read-only scanner for authenticated ChatGPT/Codex and Claude accounts across all local drives.
# Never prints access tokens, refresh tokens, id tokens, or any secrets.
#
# Usage:
#   powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\discover-accounts.ps1
#   powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\discover-accounts.ps1 -Json
#   powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\discover-accounts.ps1 -Depth 4 -IncludeExpired

param(
    [int]$Depth = 4,
    [switch]$IncludeExpired,
    [switch]$Json
)

$ErrorActionPreference = 'Stop'

# Native Win32 realpath + fast C# directory walker (deduplicates NTFS junctions and scans drives in seconds)
if (-not ([Management.Automation.PSTypeName]'AccountScan.Fs').Type) {
    Add-Type -TypeDefinition @"
using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;

namespace AccountScan {
    public sealed class Candidate {
        public string Dir;
        public string RealDir;
        public bool HasCodex;
        public bool HasClaude;
    }

    public static class Fs {
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        static extern IntPtr CreateFile(
            string lpFileName, uint dwDesiredAccess, uint dwShareMode, IntPtr lpSecurityAttributes,
            uint dwCreationDisposition, uint dwFlagsAndAttributes, IntPtr hTemplateFile);

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        static extern uint GetFinalPathNameByHandle(IntPtr hFile, StringBuilder lpszFilePath, uint cchFilePath, uint dwFlags);

        [DllImport("kernel32.dll", SetLastError = true)]
        static extern bool CloseHandle(IntPtr hObject);

        public static string RealPath(string path) {
            try {
                string full = Path.GetFullPath(path);
                IntPtr h = CreateFile(full, 0, 7, IntPtr.Zero, 3, 0x02000000, IntPtr.Zero);
                if (h == IntPtr.Zero || h == new IntPtr(-1)) return full.TrimEnd('\\').ToLowerInvariant();
                try {
                    var sb = new StringBuilder(1024);
                    uint len = GetFinalPathNameByHandle(h, sb, (uint)sb.Capacity, 0);
                    if (len > 0 && len < sb.Capacity) {
                        string res = sb.ToString();
                        if (res.StartsWith(@"\\?\UNC\", StringComparison.OrdinalIgnoreCase))
                            res = @"\\" + res.Substring(8);
                        else if (res.StartsWith(@"\\?\", StringComparison.Ordinal))
                            res = res.Substring(4);
                        return res.TrimEnd('\\').ToLowerInvariant();
                    }
                } finally {
                    CloseHandle(h);
                }
                return full.TrimEnd('\\').ToLowerInvariant();
            } catch {
                return path.TrimEnd('\\').ToLowerInvariant();
            }
        }

        private static readonly HashSet<string> Skipped = new HashSet<string>(StringComparer.OrdinalIgnoreCase) {
            "node_modules", ".git", "windows", "program files", "program files (x86)", "programdata",
            "$recycle.bin", "system volume information", "appdata", "temp", "tmp", "recovery",
            "perflogs", "msocache", "intel", "amd", "nvidia", "boot", "efi", "config.msi",
            "documents and settings", "all users", "default", "default user", "public",
            ".venv", "venv", "__pycache__", ".cache", "cache", "dist", "build", "target",
            "steamlibrary", "steam", "epic games", "xboxgames", "windowsapps", "wudownloadcache",
            ".npm", ".cargo", ".rustup", ".gradle", ".m2", ".nuget", "go", "scoop"
        };

        public static List<Candidate> FindCandidates(string[] roots, int maxDepth, string tempDirReal) {
            var results = new List<Candidate>();
            var visited = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            var stackDir = new Stack<string>();
            var stackDepth = new Stack<int>();

            for (int i = roots.Length - 1; i >= 0; i--) {
                string root = roots[i];
                if (string.IsNullOrEmpty(root) || !Directory.Exists(root)) continue;
                stackDir.Push(root);
                stackDepth.Push(0);
            }

            while (stackDir.Count > 0) {
                string cur = stackDir.Pop();
                int d = stackDepth.Pop();

                if (d > 0) {
                    CheckDir(cur, results, visited);
                }
                if (d >= maxDepth) continue;

                try {
                    var di = new DirectoryInfo(cur);
                    foreach (var sub in di.EnumerateDirectories()) {
                        if (Skipped.Contains(sub.Name)) continue;
                        string full = sub.FullName;
                        if (full.TrimEnd('\\').Equals(tempDirReal, StringComparison.OrdinalIgnoreCase)) continue;

                        if ((sub.Attributes & FileAttributes.ReparsePoint) != 0) {
                            // Inspect junction targets without recursing into symlink loops
                            CheckDir(full, results, visited);
                            continue;
                        }
                        stackDir.Push(full);
                        stackDepth.Push(d + 1);
                    }
                } catch {}
            }
            return results;
        }

        private static void CheckDir(string dir, List<Candidate> results, HashSet<string> visited) {
            bool hasCodex = false;
            bool hasClaude = false;
            try { hasCodex = File.Exists(Path.Combine(dir, "auth.json")); } catch {}
            try { hasClaude = File.Exists(Path.Combine(dir, ".credentials.json")); } catch {}
            if (!hasCodex && !hasClaude) return;

            string realDir = RealPath(dir);
            if (!visited.Add(realDir)) return;

            results.Add(new Candidate {
                Dir = Path.GetFullPath(dir),
                RealDir = realDir,
                HasCodex = hasCodex,
                HasClaude = hasClaude
            });
        }
    }
}
"@
}

$TempDir = [AccountScan.Fs]::RealPath([IO.Path]::GetTempPath())
$UserHome = $env:USERPROFILE
$DefaultCodexKey  = [AccountScan.Fs]::RealPath((Join-Path $UserHome '.codex'))
$DefaultClaudeKey = [AccountScan.Fs]::RealPath((Join-Path $UserHome '.claude'))
$MultiGptDataRoot    = (Join-Path $UserHome '.multi-gpt\data').ToLowerInvariant()
$MultiClaudeDataRoot = (Join-Path $UserHome '.multi-claude\data').ToLowerInvariant()

# Collect managed profile realpaths so junctioned profiles are recognized as already managed
$ManagedCodexKeys  = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
$ManagedClaudeKeys = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)

foreach ($pFile in @(Get-ChildItem -Path (Join-Path $UserHome '.multi-gpt\profiles\*\profile.json') -ErrorAction SilentlyContinue)) {
    try {
        $meta = Get-Content -LiteralPath $pFile.FullName -Raw | ConvertFrom-Json
        if ($meta.codexDir -and (Test-Path -LiteralPath $meta.codexDir)) {
            [void]$ManagedCodexKeys.Add([AccountScan.Fs]::RealPath($meta.codexDir))
        }
    } catch {}
}
foreach ($cDir in @(Get-ChildItem -Path (Join-Path $UserHome '.multi-claude\data\*\.claude') -Directory -Force -ErrorAction SilentlyContinue)) {
    [void]$ManagedClaudeKeys.Add([AccountScan.Fs]::RealPath($cDir.FullName))
}

function Read-SmallFile([string]$path, [int]$maxBytes = 65536) {
    try {
        if (-not [IO.File]::Exists($path)) { return $null }
        $fi = New-Object IO.FileInfo $path
        if ($fi.Length -le 0 -or $fi.Length -gt $maxBytes) { return $null }
        return [IO.File]::ReadAllText($path, [Text.Encoding]::UTF8)
    } catch {
        return $null
    }
}

function Decode-JwtPayload([string]$jwt) {
    if (-not $jwt -or -not $jwt.Contains('.')) { return $null }
    try {
        $parts = $jwt.Split('.')
        if ($parts.Length -lt 2) { return $null }
        $b64 = $parts[1].Replace('-', '+').Replace('_', '/')
        $mod = $b64.Length % 4
        if ($mod -gt 0) { $b64 += ('=' * (4 - $mod)) }
        $bytes = [Convert]::FromBase64String($b64)
        $text  = [Text.Encoding]::UTF8.GetString($bytes)
        return ($text | ConvertFrom-Json)
    } catch {
        return $null
    }
}

function Get-ClaudePlanLabel([string]$subType, [string]$tier) {
    foreach ($raw in @($subType, $tier)) {
        if (-not $raw) { continue }
        $v = $raw.ToLowerInvariant()
        if ($v -match 'max[_-]?20x') { return 'Max 20x' }
        if ($v -match 'max')        { return 'Max 5x' }
        if ($v -match 'pro')        { return 'Pro' }
        if ($v -match 'team')       { return 'Team' }
        if ($v -match 'enterprise') { return 'Enterprise' }
    }
    return 'Subscription'
}

function Read-ClaudeEmail([string]$dir, [string]$realDir) {
    $candidates = @((Join-Path $dir '.claude.json'))
    if ($realDir -eq $DefaultClaudeKey) {
        $candidates += (Join-Path $UserHome '.claude.json')
    }
    foreach ($c in $candidates) {
        $raw = Read-SmallFile $c 1048576
        if (-not $raw) { continue }
        try {
            $obj = $raw | ConvertFrom-Json
            if ($obj.oauthAccount -and $obj.oauthAccount.emailAddress) {
                return [string]$obj.oauthAccount.emailAddress
            }
        } catch {}
    }
    return $null
}

function Inspect-CodexDir([string]$dir, [string]$realDir) {
    $raw = Read-SmallFile (Join-Path $dir 'auth.json') 65536
    if (-not $raw) { return $null }
    try { $json = $raw | ConvertFrom-Json } catch { return $null }
    if (-not $json.tokens -or -not $json.tokens.access_token) { return $null }
    $access = [string]$json.tokens.access_token
    if ([string]::IsNullOrWhiteSpace($access)) { return $null }

    $idPayload     = Decode-JwtPayload ([string]$json.tokens.id_token)
    $accessPayload = Decode-JwtPayload $access

    $email = $null
    if ($idPayload -and $idPayload.email) { $email = [string]$idPayload.email }
    elseif ($accessPayload -and $accessPayload.'https://api.openai.com/profile' -and $accessPayload.'https://api.openai.com/profile'.email) {
        $email = [string]$accessPayload.'https://api.openai.com/profile'.email
    }

    $plan = $null
    foreach ($p in @($idPayload, $accessPayload)) {
        if ($p -and $p.'https://api.openai.com/auth' -and $p.'https://api.openai.com/auth'.chatgpt_plan_type) {
            $plan = [string]$p.'https://api.openai.com/auth'.chatgpt_plan_type
            break
        }
    }

    $nowUnix = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    $exp = $null
    if ($accessPayload -and $accessPayload.exp) { $exp = [int64]$accessPayload.exp }
    $hasRefresh = -not [string]::IsNullOrWhiteSpace([string]$json.tokens.refresh_token)

    $tokenStatus = 'valid'
    $expiresAtIso = $null
    if ($null -ne $exp) {
        $expiresAtIso = [DateTimeOffset]::FromUnixTimeSeconds($exp).UtcDateTime.ToString('yyyy-MM-ddTHH:mm:ssZ')
        if ($exp -le $nowUnix) {
            $tokenStatus = if ($hasRefresh) { 'refreshable' } else { 'expired' }
        }
    }

    $role = 'unmanaged'
    if ($realDir -eq $DefaultCodexKey) { $role = 'default' }
    elseif ($ManagedCodexKeys.Contains($realDir) -or $realDir.StartsWith($MultiGptDataRoot)) { $role = 'managed' }

    $label = Split-Path -Leaf $dir
    if ($label -ieq '.codex' -or $label -ieq 'codex') {
        $parentName = Split-Path -Leaf (Split-Path -Parent $dir)
        if ($parentName) { $label = $parentName }
    }

    return [PSCustomObject]@{
        Client      = 'gpt'
        Label       = $label
        Email       = if ($email) { $email } else { '(unknown)' }
        Plan        = if ($plan) { $plan } else { '(unknown)' }
        TokenStatus = $tokenStatus
        ExpiresAt   = $expiresAtIso
        Role        = $role
        Path        = $dir
    }
}

function Inspect-ClaudeDir([string]$dir, [string]$realDir) {
    $raw = Read-SmallFile (Join-Path $dir '.credentials.json') 65536
    if (-not $raw) { return $null }
    try { $json = ($raw -replace "`r", '') | ConvertFrom-Json } catch { return $null }
    if (-not $json.claudeAiOauth -or -not $json.claudeAiOauth.accessToken) { return $null }
    if ([string]::IsNullOrWhiteSpace([string]$json.claudeAiOauth.accessToken)) { return $null }

    $oauth = $json.claudeAiOauth
    $plan  = Get-ClaudePlanLabel ([string]$oauth.subscriptionType) ([string]$oauth.rateLimitTier)
    $email = Read-ClaudeEmail $dir $realDir

    $nowMs = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
    $hasRefresh = -not [string]::IsNullOrWhiteSpace([string]$oauth.refreshToken)
    $tokenStatus = 'valid'
    $expiresAtIso = $null
    if ($oauth.expiresAt) {
        $expMs = [int64]$oauth.expiresAt
        $expiresAtIso = [DateTimeOffset]::FromUnixTimeMilliseconds($expMs).UtcDateTime.ToString('yyyy-MM-ddTHH:mm:ssZ')
        if ($expMs -le $nowMs) {
            $tokenStatus = if ($hasRefresh) { 'refreshable' } else { 'expired' }
        }
    }

    $role = 'unmanaged'
    if ($realDir -eq $DefaultClaudeKey) { $role = 'default' }
    elseif ($ManagedClaudeKeys.Contains($realDir) -or $realDir.StartsWith($MultiClaudeDataRoot)) { $role = 'managed' }

    $label = Split-Path -Leaf $dir
    if ($label -ieq '.claude' -or $label -ieq 'claude') {
        $parentName = Split-Path -Leaf (Split-Path -Parent $dir)
        if ($parentName) { $label = $parentName }
    }

    return [PSCustomObject]@{
        Client      = 'claude'
        Label       = $label
        Email       = if ($email) { $email } else { '(unknown)' }
        Plan        = $plan
        TokenStatus = $tokenStatus
        ExpiresAt   = $expiresAtIso
        Role        = $role
        Path        = $dir
    }
}

# Build scan roots: %USERPROFILE% + every ready local fixed/removable drive (C:\ through Z:\)
$Roots = New-Object 'System.Collections.Generic.List[string]'
if ($UserHome -and [IO.Directory]::Exists($UserHome)) { $Roots.Add($UserHome) }
foreach ($drive in [IO.DriveInfo]::GetDrives()) {
    if ($drive.IsReady -and ($drive.DriveType -eq [IO.DriveType]::Fixed -or $drive.DriveType -eq [IO.DriveType]::Removable)) {
        if ($drive.Name -match '^[C-Z]:\\$') {
            $Roots.Add($drive.Name)
        }
    }
}

$Candidates = [AccountScan.Fs]::FindCandidates($Roots.ToArray(), $Depth, $TempDir)
$Found = New-Object 'System.Collections.Generic.List[object]'

foreach ($cand in $Candidates) {
    if ($cand.HasCodex) {
        $rec = Inspect-CodexDir $cand.Dir $cand.RealDir
        if ($rec -and ($IncludeExpired -or $rec.TokenStatus -ne 'expired')) { $Found.Add($rec) }
    }
    if ($cand.HasClaude) {
        $rec = Inspect-ClaudeDir $cand.Dir $cand.RealDir
        if ($rec -and ($IncludeExpired -or $rec.TokenStatus -ne 'expired')) { $Found.Add($rec) }
    }
}

$Sorted = @($Found | Sort-Object Client, Role, Email, Path)

if ($Json) {
    if ($Sorted.Count -eq 0) {
        '[]'
    } else {
        $arr = New-Object 'System.Collections.ArrayList'
        foreach ($item in $Sorted) { [void]$arr.Add($item) }
        ConvertTo-Json -InputObject $arr -Depth 4
    }
} else {
    if ($Sorted.Count -eq 0) {
        Write-Host 'No authenticated ChatGPT/Codex or Claude accounts found across local drives.' -ForegroundColor Yellow
    } else {
        Write-Host ''
        Write-Host "Found $($Sorted.Count) authenticated account(s) (read-only, no tokens printed):" -ForegroundColor Green
        $Sorted | Format-Table -AutoSize Client, Role, Email, Plan, TokenStatus, Path
    }
}
