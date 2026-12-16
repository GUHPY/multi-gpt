# How It Works — Multi Desktop Clients for GPT and Claude

Technical overview of how this repository isolates **ChatGPT Desktop (`OpenAI.Codex`) + Codex CLI** and **Claude Desktop + Claude Code** on Windows without modifying or patching official binaries. For the dedicated Multi-Claude walkthrough and full 8-variable Claude privacy matrix, also see [`MULTI-CLAUDE.md`](MULTI-CLAUDE.md).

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
- **Global bundled-plugin materialization & in-app browser protection (`repair-codex-bundled-plugins.ps1`):** Files under `C:\Program Files\WindowsApps\OpenAI.Codex_*` carry the Windows Store EFS `Encrypted` attribute. On Windows Home / EFS-disabled drives, `OpenAI.Codex`'s native `CopyFileEx` copy of `app\resources\plugins\openai-bundled` fails with `errno 6000` (`ERROR_ENCRYPTION_FAILED`), leaving `plugins\cache\openai-bundled\` empty and disabling `node_repl`'s in-app browser backend (`browser@openai-bundled`) and `codex-app-tools@openai-bundled`. `multi-gpt add` automatically materializes `openai-bundled` via plain-byte copy (`ReadAllBytes` / `WriteAllBytes`) + `codex.exe app-server` (`marketplace/add` + `plugin/install`), writes `<CODEX_HOME>\AGENTS.md` so synced Claude Cowork skills (`mcp__Claude_Browser__*`) never mislead Codex Desktop, and exposes `multi-gpt repair-plugins [id]` and `multi-gpt verify-plugins [id]` for global repair and verification (including the default `~/.codex` profile).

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

## 5. Dynamic Protocol Fallback Routers (`codex://` and `claude://`)

Windows MSIX protocol registrations (`codex://` for ChatGPT Desktop and `claude://` for Claude Desktop) always route to the default packaged app instance.

- **Multi-GPT Router (`codex://`):** `src/windows/codex-url-router.ps1` (registered as `MultiGPT.URL` by `scripts/register-codex-router.ps1`) dynamically loads all profiles from `%USERPROFILE%\.multi-gpt\profiles\*\profile.json`, shows a dark topmost WinForms picker with `[running]` indicators and `1`–`9` / `Esc` hotkeys, and forwards `--single-argument "<url>"` with the chosen profile's `CODEX_HOME`, `CODEX_ELECTRON_USER_DATA_PATH`, `--user-data-dir`, and telemetry opt-out variables.
- **Multi-Claude Router (`claude://`):** `src/windows/claude-url-router.ps1` (registered as `MultiClaude.URL` by `scripts/register-claude-router.ps1`) dynamically loads all profiles from `%USERPROFILE%\.multi-claude\profiles\*` (reading `profile.json` created by `scripts/configure-claude-privacy.ps1`), shows the same dark topmost picker, and launches the chosen Claude profile with `--user-data-dir`, `CLAUDE_CONFIG_DIR`, Claude's full telemetry opt-out environment variables, and `-- "<url>"`.
- **Windows 11 `UserChoice` confirmation & reset:** Windows 11 protects protocol defaults via signed `UserChoice` hashes. Running either `register-*-router.ps1` script clears stale subkeys, registers the ProgID and `RegisteredApplications` entry, notifies Windows Shell (`SHChangeNotify`), and prints the active `AssocQueryString` result. If the resolved ProgID is not `MultiGPT.URL` / `MultiClaude.URL` (for instance on first setup or after an MSIX auto-update), confirm once in `Win + R` → `ms-settings:defaultapps` → *Choose defaults by link type* → `CODEX` / `CLAUDE` → select the router → *Set default*.
