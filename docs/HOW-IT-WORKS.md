# How `multi-gpt` Works

Technical overview of how `multi-gpt` isolates ChatGPT Desktop (`OpenAI.Codex`) and Codex CLI on Windows without modifying or patching official binaries.

---

## 1. Electron & Chromium Isolation (`OpenAI.Codex`)

ChatGPT Desktop on Windows (`OpenAI.Codex`) is an MSIX-packaged Electron/Chromium app (`ChatGPT.exe` + `chrome.dll` + `resources\app.asar`) exposed via the `chatgpt-desktop.exe` app execution alias.

### Why `--user-data-dir` alone is not enough

During early bootstrap (`app.asar`), `ChatGPT.exe` calls:

```js
app.setPath("userData", resolveUserData({
  appDataPath: app.getPath("appData"),
  buildFlavor,
  env: process.env,
}))
```

`resolveUserData` checks `process.env.CODEX_ELECTRON_USER_DATA_PATH`:
- **When unset:** Electron forces `userData` back to `%APPDATA%\Codex` (the default app's folder), causing isolated windows to inherit the default app's saved account list and single-instance lock.
- **When set:**
  1. `app.setPath("userData", ...)` resolves to the profile's isolated directory.
  2. `hasExplicitUserDataPath` becomes `true`, granting an independent single-instance lock.
  3. The internal `app-server` control socket and `CODEX_HOME` stay scoped to that profile.

Every `multi-gpt` launch therefore sets all three together:
1. `CODEX_ELECTRON_USER_DATA_PATH = <dataDir>\web`
2. `--user-data-dir="<dataDir>\web"`
3. `CODEX_HOME = <dataDir>\.codex`

### Keeping profile data outside `AppData`

Windows MSIX packages virtualize writes under `%APPDATA%` and `%LOCALAPPDATA%` into `Packages\<PackageFamilyName>\LocalCache`, which can be removed when the app is reset or reinstalled. Keeping data under `%USERPROFILE%\.multi-gpt\data\ChatGPT-<id>` (or `<Drive>:\multi-gpt\data\ChatGPT-<id>` when `--drive` is specified) avoids MSIX virtualization.

---

## 2. Isolated Codex CLI & Simultaneous Authenticated Terminals

Each profile has its own `CODEX_HOME` (`<dataDir>\.codex`) with a pre-seeded `config.toml`:

```toml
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
```

### Key design choices

- **File-backed auth (`cli_auth_credentials_store = "file"` and `mcp_oauth_credentials_store = "file"`):** keeps `auth.json` strictly inside each profile's `CODEX_HOME`, avoiding collisions in Windows Credential Manager so multiple `codex-<id>` terminals and Desktop windows stay logged in concurrently.
- **UTF-8 without BOM:** PowerShell 5.1's `Set-Content -Encoding UTF8` writes a UTF-8 BOM (`EF BB BF`), which breaks `ChatGPT.exe`'s JavaScript TOML parser (`Invalid TOML document`). `multi-gpt.ps1` writes `config.toml` and `profile.json` using `System.Text.UTF8Encoding($false)`.
- **Unelevated Windows sandbox (`[windows] sandbox = "unelevated"`):** avoids triggering an elevated UAC sandbox setup prompt on every new profile.
- **Clean environment:** `Set-IsolatedPrivacyEnv` strips any inherited `CODEX_*`, `OPENAI_*`, `CHATGPT_*`, and `OTEL_*` variables before setting the profile's own variables.
- **Per-profile terminal shims:** `multi-gpt add` generates `codex-<id>.cmd` in `%USERPROFILE%\.multi-gpt\bin` (and mirrors it to `%USERPROFILE%\.local\bin` if present so already-open terminals work immediately).

---

## 3. Telemetry & Analytics Opt-Out

| Layer | Settings applied |
| --- | --- |
| **`config.toml`** | `[analytics] enabled = false`, `[feedback] enabled = false`, `[otel] log_user_prompt = false`, `exporter = "none"`, `trace_exporter = "none"`, `metrics_exporter = "none"` |
| **Environment variables** | `CODEX_DISABLE_ANALYTICS=1`, `OPENAI_TELEMETRY_DISABLED=1`, `OTEL_SDK_DISABLED=true`, `OTEL_TRACES_EXPORTER=none`, `OTEL_METRICS_EXPORTER=none`, `OTEL_LOGS_EXPORTER=none`, `DO_NOT_TRACK=1` |
| **Chromium flags** | `--disable-crash-reporter`, `--no-pings` |

Disabling telemetry does **not** interfere with local session transcripts (`<CODEX_HOME>\sessions\*.jsonl`) or local token-counting tools that scan Codex session files.

---

## 4. Colored Badge Icons & Separate Taskbar Buttons

- **Badge icon rendering (`MultiGpt.Icon.RenderBadge`):** `OpenAI.Codex` ships a monochrome white 256×256 glyph on a transparent background (`assets\Square44x44Logo.targetsize-256_altform-unplated.png`). `MultiGpt.cs` draws a rounded square filled with the profile's hex color, composites the official white glyph on top, and writes a multi-resolution `.ico` (`16, 24, 32, 48, 64, 128, 256 px`).
- **Taskbar grouping (`MultiGpt.Window.Tag`):** each Start Menu `.lnk` carries `AppUserModelID = MultiGPT.<id>` and launches `conhost.exe --headless powershell.exe ... multi-gpt.ps1 open <id>`. While the profile is running, the hidden watcher tags its top-level windows with the matching `AppUserModelID`, relaunch metadata, and `.ico`, then refreshes the taskbar slot via `ITaskbarList`.
- **Metadata storage (`profile.json`):** `name`, `displayName`, `color`, `dataDir`, `webDir`, `codexDir`, and `shortcut` are stored in `%USERPROFILE%\.multi-gpt\profiles\<id>\profile.json` so all CLI commands and the URL router work seamlessly with custom display names and secondary drives.

---

## 5. Dynamic `codex://` Protocol Fallback Router

Windows MSIX protocol registrations (`codex://`) route to the default packaged app instance.

- `src/windows/codex-url-router.ps1` (registered as `MultiGPT.URL` / **Multi-GPT Router** by `scripts/register-codex-router.ps1`) dynamically loads all profiles from `%USERPROFILE%\.multi-gpt\profiles\*\profile.json`, shows a dark topmost WinForms picker with `[running]` indicators and `1`–`9` / `Esc` hotkeys, and forwards `--single-argument "<url>"` with the chosen profile's `CODEX_HOME`, `CODEX_ELECTRON_USER_DATA_PATH`, `--user-data-dir`, and telemetry opt-out variables.
- Because Windows 11 protects protocol defaults via signed `UserChoice`, set **Multi-GPT Router** as default once in **Settings → Default apps → Choose defaults by link type → `CODEX`** (`Win + R` → `ms-settings:defaultapps`).
