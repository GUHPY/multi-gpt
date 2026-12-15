# AI Agent Instructions — Setting Up `multi-gpt`

This guide instructs any AI coding agent (Antigravity, Claude Code, Codex, Cursor, etc.) on how to install, isolate, configure, and authenticate multiple **ChatGPT Desktop (`OpenAI.Codex`) + Codex CLI** accounts on Windows with **zero telemetry**, **full per-account isolation**, and **simultaneous authenticated Codex terminals**.

> **Language:** Communicate with the user in whatever language they are using, while keeping all generated config files and technical identifiers clean and standard.

---

## 1. Mandatory Technical & Isolation Requirements

Every instance created by the agent **MUST** enforce all of the following mechanisms and verified fixes:

### 1.1 Full Session, Storage, and Auth Isolation
1. **Set `CODEX_ELECTRON_USER_DATA_PATH` AND `--user-data-dir` together (CRITICAL):**
   - During early bootstrap, `ChatGPT.exe` (`OpenAI.Codex`) explicitly calls `app.setPath("userData", ...)` and forces Electron's `userData` back to `%APPDATA%\Codex` unless `CODEX_ELECTRON_USER_DATA_PATH` is set.
   - Without `CODEX_ELECTRON_USER_DATA_PATH`, isolated instances still display the default app's saved accounts on the *"Welcome back"* screen.
   - Both `multi-gpt.ps1` and `codex-url-router.ps1` must set `CODEX_ELECTRON_USER_DATA_PATH = <webDir>` alongside `--user-data-dir="<webDir>"`.
2. **Store profile data outside `%APPDATA%` / `%LOCALAPPDATA%`:**
   - Windows MSIX packages virtualize writes inside `AppData` into `Packages\<PackageFamilyName>\LocalCache`, which can be wiped on app reset/reinstall.
   - On the system drive (`C:`), store data in `%USERPROFILE%\.multi-gpt\data\ChatGPT-<id>`.
   - On any secondary drive chosen by the user (e.g. `D:`, `E:`), store data in `<Drive>:\multi-gpt\data\ChatGPT-<id>` (via `--drive <X>`) or a custom directory (via `--data-root "<path>"`).
3. **Dedicated `CODEX_HOME` with file-backed credentials:**
   - Each instance gets its own `CODEX_HOME` (`<dataDir>\.codex`), isolating `auth.json`, `installation_id`, `state_5.sqlite`, `logs_2.sqlite`, `sessions/`, `cache/`, and `config.toml`.
   - `cli_auth_credentials_store = "file"` and `mcp_oauth_credentials_store = "file"` **MUST** be set so accounts never collide in Windows Credential Manager and multiple `codex-<id>` terminals can run simultaneously already authenticated.
4. **Drop inherited environment variables on every launch:**
   - Clear all inherited `CODEX_*`, `OPENAI_*`, `CHATGPT_*`, and `OTEL_*` variables before setting the target profile's `CODEX_HOME`, `CODEX_ELECTRON_USER_DATA_PATH`, and telemetry opt-out variables.

### 1.2 Telemetry, Analytics, Feedback, and OTEL Opt-Out
1. **Per-profile `config.toml` (MUST be written as UTF-8 WITHOUT BOM):**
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
2. **Environment variables applied on Desktop (`open`), CLI (`codex`), and router (`codex://`) launches:**
   - `CODEX_DISABLE_ANALYTICS=1`
   - `OPENAI_TELEMETRY_DISABLED=1`
   - `OTEL_SDK_DISABLED=true`
   - `OTEL_TRACES_EXPORTER=none`
   - `OTEL_METRICS_EXPORTER=none`
   - `OTEL_LOGS_EXPORTER=none`
   - `DO_NOT_TRACK=1`
3. **Chromium privacy flags passed to `chatgpt-desktop.exe`:**
   - `--user-data-dir="<webDir>" --disable-crash-reporter --no-pings`

### 1.3 Verified Fixes & Pitfalls the Agent Must Respect
- **UTF-8 without BOM in `config.toml`:** Windows PowerShell 5.1's `Set-Content -Encoding UTF8` writes a UTF-8 BOM (`EF BB BF`). While `codex.exe` (Rust) tolerates it, `ChatGPT.exe`'s JS TOML parser rejects it (`Invalid TOML document`). Always write `config.toml` via `[IO.File]::WriteAllText(..., New-Object System.Text.UTF8Encoding $false)` and verify `hasBOM = False`.
- **`[windows] sandbox = "unelevated"`:** Preconfigured in `config.toml` so new profiles do not show the *"Windows setup was not completed — Continue without administrator access"* banner.
- **Terminal shims in both `~/.multi-gpt/bin` and `~/.local/bin`:** `install.ps1` and `multi-gpt.ps1` write `multi-gpt.cmd` and `codex-<id>.cmd` to `%USERPROFILE%\.local\bin` (when present) as well as `%USERPROFILE%\.multi-gpt\bin`, so already-open Windows Terminal sessions pick up new commands immediately without needing a `WM_SETTINGCHANGE` reload.
- **NEVER launch GUI windows from the agent's shell:** Many Windows agent runners execute on a hidden/isolated desktop (`WinSta0\exebox-*`). Launching `ChatGPT.exe` or `.lnk` shortcuts from that shell opens invisible windows that hold Electron's single-instance lock, causing clicks in the user's real Start Menu to silently exit. **Always let the user open the Start Menu shortcuts directly on their own desktop.**
- **Dynamic `codex://` fallback router (`Multi-GPT Router`):** Register `scripts\register-codex-router.ps1` at finalization. It dynamically loads every profile from `%USERPROFILE%\.multi-gpt\profiles\*\profile.json`.

---

## 2. Mandatory Interactive Workflow

Follow this exact step-by-step workflow with the user.

### Step 0 — Preflight & Base Install
1. Run a read-only environment check:
   - Confirm `OpenAI.Codex` is installed (`Get-AppxPackage -Name OpenAI.Codex`) and `%LOCALAPPDATA%\Microsoft\WindowsApps\chatgpt-desktop.exe` exists.
   - Check `codex --version` (or bundled `app\resources\codex.exe`).
   - List available filesystem drives (`Get-PSDrive -PSProvider FileSystem | Select-Object Name, Free`) so you can validate the user's install drive choice.
   - Check if any profiles already exist under `%USERPROFILE%\.multi-gpt\profiles` (if so, start numbering at the next instance index).
2. Install/update `multi-gpt`:
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1
   ```
3. Briefly tell the user that **Instance 1** is their existing default ChatGPT Desktop (left untouched), and begin the loop at **Instance 2** (or the next available index).

---

### Step 1 — Per-Instance Creation & Device-Auth Loop (Repeat Until User Finishes)

Repeat steps **1A through 1D** for each instance (`Instance 2`, `Instance 3`, `Instance 4`, ...):

#### 1A. Ask the User for Instance Details
Prompt the user cleanly with these three fields (localized to the user's language if they are not speaking English):

```text
For instance <N>:
- App display name: (suggested: ChatGPT (<email or label>))
- Icon color (hex, e.g. #990f0f, #990f84, #140f99, #ccad00, or color name):
- Install drive (available: C:, D:, ... — default: C:):

(Reply "done" / "stop" / "finish" when all accounts are configured.)
```

> When the user indicates they are finished (e.g. *"done"*, *"stop"*, *"finish"*, *"that's all"*), exit the loop and proceed to **Step 2 (Finalization)**.

#### 1B. Create the Isolated Profile
1. Derive a clean, unique CLI `<id>` (`^[A-Za-z0-9_-]{1,32}$`) from the display name (e.g. `ChatGPT (work@example.com)` → `work`; `ChatGPT (team)` → `team`). If an ID already exists, append a numeric suffix or confirm with the user.
2. Run `multi-gpt add`:
   ```powershell
   multi-gpt add <id> --color <hex> --display-name "<Display Name>" --drive <Drive>
   ```
   *(If the user provided a full custom directory instead of a drive letter, use `--data-root "<path>"`.)*
3. Confirm `profile.json`, `icon.ico`, Start Menu `.lnk`, `config.toml` (no BOM), and `codex-<id>.cmd` were created cleanly.

#### 1C. Authenticate via CLI `--device-auth` and Send Link + Code in Chat
1. Start the login command in the **background** (non-blocking background task):
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\.multi-gpt\app\multi-gpt.ps1" codex <id> login --device-auth
   ```
2. Capture its initial output to extract:
   - **URL:** `https://auth.openai.com/codex/device`
   - **One-time code:** `XXXX-XXXX` (expires in 15 minutes)
3. **Send both the clickable URL and the code directly in chat** (so the user never struggles with terminal copy/paste), clearly naming which instance is being logged in:
   ```text
   Sign-in for instance <N> — <Display Name> (`codex-<id>`):
   - Link: https://auth.openai.com/codex/device
   - Code: `XXXX-XXXX`

   Tip: open in an incognito/private window or the matching browser profile to avoid cookie mix-ups. Let me know once you finish (or wait for automatic confirmation here).
   ```
4. Once the background login task finishes with exit code `0` (or the user confirms completion):
   - Verify with `codex-<id> login status`.
   - Decode **ONLY** `email` and `https://api.openai.com/auth -> chatgpt_plan_type` from the JWT payload in `<codexDir>\auth.json` (**NEVER print `access_token`, `refresh_token`, `id_token`, or any secret**).
   - Confirm to the user: `✓ <Display Name> signed in as <email> (plan: <plan>)`.
   - If the user accidentally signed into the wrong account, offer to run `codex-<id> logout` and re-run `--device-auth` before moving on.

#### 1D. Prompt for the Next Instance
Immediately increment `<N>` to `<N + 1>` and repeat **1A** until the user says to finish.

---

### Step 2 — Finalization & Full Audit (When User Says Done)

1. **Register the dynamic `codex://` fallback router (`Multi-GPT Router`):**
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\register-codex-router.ps1
   ```
2. **Verify every configured profile:**
   - Run `multi-gpt doctor` and `multi-gpt list`.
   - Confirm for every profile:
     - Start Menu `.lnk` exists with `AppUserModelID = MultiGPT.<id>` and non-empty `icon.ico`.
     - `config.toml` has `hasBOM = False`, `cli_auth_credentials_store = "file"`, `[windows] sandbox = "unelevated"`, `[analytics] enabled = false`, `[feedback] enabled = false`, `[otel] exporter = "none"`.
     - `codex-<id> login status` returns `Logged in using ChatGPT` (plus verified email & plan, without printing any tokens).
3. **Do NOT launch Desktop GUI windows from the agent shell.**
4. **Deliver a concise final summary:**
   - Summary table: `Instance | Display Name | Color | Account / Plan | Data Path / CODEX_HOME | Terminal Command`.
   - Tell the user to open the Start Menu shortcuts directly on their desktop (and pin the colored icons to the taskbar), and that they can run all `codex-<id>` terminals simultaneously.
   - Brief notes:
     - **Default `codex://` handler on Windows 11:** to make `codex://` links open the **Multi-GPT Router**, open `Win + R` → `ms-settings:defaultapps` → *Choose defaults by link type* → `CODEX` → select **Multi-GPT Router** → *Set default*.
     - **Switching workspaces (Team/Business ↔ Personal):** tokens issued via `--device-auth` are scoped to the workspace chosen at sign-in (`HTTP 401 Unauthorized` on in-app workspace switch). To switch workspaces later, either re-run `codex-<id> login --device-auth` picking the other workspace, or sign out in the Desktop app and sign in via the regular browser OAuth flow (one profile at a time because of localhost port `1455`).
     - **MSIX toast notifications:** notification action buttons target the exact profile; clicking the notification body activates the MSIX package's default window (Windows WinRT/MSIX limitation — use the buttons or the colored taskbar icon).
