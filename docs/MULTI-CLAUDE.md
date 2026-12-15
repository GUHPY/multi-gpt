# Multi-Claude Guide — Isolation, Maximum Telemetry Opt-Out & OAuth Fallback Router

This guide explains how to run multiple isolated **Claude Desktop** and **Claude Code** accounts side by side on Windows using [`thomasog/multi-claude`](https://github.com/thomasog/multi-claude) combined with this repository's privacy hardening (`scripts/configure-claude-privacy.ps1`) and OAuth fallback router (`src/windows/claude-url-router.ps1` + `scripts/register-claude-router.ps1`).

Claude offers even more granular telemetry, error reporting, and non-essential traffic controls than Codex — this setup enables all of them per profile without touching your default Claude Desktop install.

---

## 1. Prerequisites & Base Install

1. Install the official **Claude Desktop** MSIX app from Anthropic.
2. Install [`thomasog/multi-claude`](https://github.com/thomasog/multi-claude):
   ```powershell
   irm https://raw.githubusercontent.com/thomasog/multi-claude/main/install.ps1 | iex
   ```
3. Verify the installation:
   ```powershell
   multi-claude doctor
   ```

Your original **Claude** app remains untouched as **Instance 1**.

---

## 2. Creating an Isolated Profile

Create each additional profile with a dedicated `--claude-code own` directory so Claude Desktop and Claude Code never share credentials, history, or settings across accounts:

```powershell
multi-claude add <id> --color <hex> --claude-code own
```

Example:
```powershell
multi-claude add work --color 609c00 --claude-code own
```

What `multi-claude add` creates:
- Isolated Chromium/Electron data directory: `%USERPROFILE%\.multi-claude\data\Claude-<id>`
- Isolated Claude Code config directory: `%USERPROFILE%\.multi-claude\data\Claude-<id>\.claude`
- Recolored multi-resolution icon: `%USERPROFILE%\.multi-claude\profiles\<id>\icon.ico`
- Dedicated Start Menu shortcut with `AppUserModelID = MultiClaude.<id>` (separate Windows taskbar icon)

---

## 3. Applying Maximum Telemetry Opt-Out & Isolation

Run `scripts/configure-claude-privacy.ps1` right after `multi-claude add`:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\configure-claude-privacy.ps1 `
  -Profile <id> `
  -Color <hex> `
  -DisplayName "Claude (<label>)" `
  -Drive C
```

### Supported Parameters

| Parameter | Purpose |
| --- | --- |
| `-Profile <id>` | Required. Profile ID created with `multi-claude add`. |
| `-Color <hex>` | Hex color saved into `profile.json` for `Multi-Claude Router`. |
| `-DisplayName "<name>"` | Friendly display name shown in `Multi-Claude Router`. |
| `-Drive <X>` | Optional secondary drive (e.g. `D`, `E`). Moves `<dataDir>` to `<X>:\multi-claude\data\Claude-<id>` and creates an NTFS junction at `%USERPROFILE%\.multi-claude\data\Claude-<id>` so `multi-claude` continues working transparently. |
| `-LinkExistingConfigDir "<path>"` | Optional. Replaces the empty `<dataDir>\.claude` with an NTFS junction pointing to an existing `.claude` folder so existing conversations, logs, and token counts continue seamlessly. |

### Telemetry & Privacy Variables Applied

`configure-claude-privacy.ps1` merges the following environment block non-destructively into `<dataDir>\.claude\settings.json` (written as **UTF-8 without BOM**), and `claude-url-router.ps1` also sets the same variables whenever launching an instance via `claude://`:

| Variable | Value | Effect |
| --- | --- | --- |
| `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC` | `1` | Master switch disabling non-essential network traffic (telemetry, error reporting, autoupdater/feedback pings) |
| `DISABLE_TELEMETRY` | `1` | Disables Statsig / usage telemetry events |
| `DISABLE_ERROR_REPORTING` | `1` | Disables Sentry crash and error reporting |
| `DISABLE_BUG_COMMAND` | `1` | Disables the `/bug` submission endpoint |
| `CLAUDE_CODE_DISABLE_FEEDBACK_SURVEY` | `1` | Disables in-session feedback prompts |
| `CLAUDE_CODE_SEND_FEEDBACK` | `0` | Disables feedback payload transmission |
| `OTEL_SDK_DISABLED` | `true` | Disables the OpenTelemetry SDK |
| `DO_NOT_TRACK` | `1` | Signals Do Not Track across compatible tooling |

> Disabling these variables does **not** affect local `.claude` transcripts, local usage logs, or local token counters that read session files on disk.

---

## 4. Signing In (Email Code vs. OAuth Fallback Router)

You have two ways to sign into each isolated Claude Desktop profile:

### Option A — Sign In by Email Code (Fastest, Zero OS Protocol Changes)
Open the profile's Start Menu shortcut directly on your desktop, choose **Continue with email**, and paste the verification code sent to your inbox. No browser protocol redirect is involved.

### Option B — Sign In via OAuth (`claude://` Fallback Router)
If you prefer **Continue with Google** or browser OAuth login, Claude redirects back to Windows using a `claude://` URI. By default, Windows always sends `claude://` links to the primary Claude Desktop app.

Install and register **Multi-Claude Router** to intercept `claude://` links and let you pick which profile receives the callback:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\register-claude-router.ps1
```

Then confirm the default once in Windows 11:
1. Press `Win + R`, run `ms-settings:defaultapps`, and press **Enter**.
2. Click **Choose defaults by link type** (near the bottom).
3. Search for **`CLAUDE`**, select **Multi-Claude Router**, and click **Set default**.

#### How `Multi-Claude Router` Works
- Dynamically discovers every profile under `%USERPROFILE%\.multi-claude\profiles\*` (reading `profile.json` when present) plus `Claude (Original)`.
- Highlights currently running profiles with `[running]` and supports `1`–`9` / `Esc` keyboard shortcuts.
- Launches the chosen profile with its isolated `--user-data-dir`, `CLAUDE_CONFIG_DIR`, full Claude telemetry opt-out environment variables, and `-- "<claude://url>"`.

#### Resetting the Fallback Router After a Claude Update
Claude Desktop is a Windows MSIX app. When it auto-updates, Windows may silently reset the `claude://` protocol association back to the main Claude app.

To restore the fallback picker immediately:
1. Run:
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\register-claude-router.ps1
   ```
2. Check the `Resolved ProgId:` line printed by the script. If it is not `MultiClaude.URL`, reopen `Win + R` → `ms-settings:defaultapps` → **Choose defaults by link type** → **`CLAUDE`** → select **Multi-Claude Router** → **Set default**.

---

## 5. Simultaneous Claude Code Terminals & Remote Control

Because each profile owns an isolated `CLAUDE_CONFIG_DIR`, you can run multiple Claude Code terminals concurrently on different accounts:

```powershell
# Launch Claude Code inside a specific profile's isolated config
multi-claude code work
multi-claude code personal

# Start a Remote Control session inside a specific profile
multi-claude code work remote-control
```

---

## 6. Known Windows Caveats

- **Never launch Claude Desktop shortcuts from an isolated agent shell:** Launch Start Menu shortcuts directly on your interactive Windows desktop so Electron windows never open trapped on a hidden desktop holding the single-instance lock.
- **MSIX system tray icons:** All running Claude Desktop instances use the app's bundled monochrome tray icon; use the colored taskbar buttons (`MultiClaude.<id>`) to tell profiles apart.
- **Renaming Start Menu shortcuts:** Every Claude profile gets a Start Menu shortcut in `%APPDATA%\Microsoft\Windows\Start Menu\Programs\`. If you want a custom Start Menu display name (e.g. `Claude (work).lnk`), rename the `.lnk` file in `%APPDATA%\Microsoft\Windows\Start Menu\Programs\` to `<Display Name>.lnk` — its `AppUserModelID` (`MultiClaude.<id>`), target command, and colored icon remain intact.
- **Discovering existing authenticated `.claude` folders:** Run `powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\discover-accounts.ps1` (read-only, never prints tokens) to locate existing authenticated `.claude` folders across all drives before creating new profiles so you can relocate/link them directly via `-LinkExistingConfigDir`.
