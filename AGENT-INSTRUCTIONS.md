# AI Agent Instructions — Multi Desktop Clients for GPT and Claude

This guide instructs any AI coding agent (**Antigravity**, **Claude Code**, **Codex**, **Cursor**, etc.) on how to interactively discover existing authenticated accounts across all drives, relocate/reuse valid credentials or authenticate new ones, isolate and harden against telemetry, create Start Menu shortcuts, and configure **OAuth fallback link routers** (`Multi-GPT Router` and `Multi-Claude Router`) for **ChatGPT Desktop (`OpenAI.Codex`) + Codex CLI** and/or **Claude Desktop + Claude Code** on Windows.

> **Language:** Communicate with the user in whatever language they are using, while keeping all generated config files, scripts, and technical identifiers clean and standard.

---

## 1. Mandatory Technical & Isolation Standards

### 1.1 Multi-GPT (ChatGPT Desktop `OpenAI.Codex` + Codex CLI)
Every ChatGPT/Codex profile created by the agent **MUST** enforce all of the following verified mechanisms:
1. **Set `CODEX_ELECTRON_USER_DATA_PATH` AND `--user-data-dir` together (CRITICAL):**
   - `ChatGPT.exe` calls `app.setPath("userData", ...)` during bootstrap and forces `userData` back to `%APPDATA%\Codex` unless `CODEX_ELECTRON_USER_DATA_PATH` is set.
   - Without `CODEX_ELECTRON_USER_DATA_PATH`, isolated windows still show the default app's saved accounts ("Welcome back").
   - Always launch with `CODEX_ELECTRON_USER_DATA_PATH=<webDir>`, `--user-data-dir="<webDir>"`, and `CODEX_HOME=<codexDir>`.
2. **Store profile data outside `%APPDATA%` / `%LOCALAPPDATA%`:**
   - Avoids MSIX `AppData` virtualization. System drive (`C:`) uses `%USERPROFILE%\.multi-gpt\data\ChatGPT-<id>`; secondary drives use `<Drive>:\multi-gpt\data\ChatGPT-<id>` (`--drive <X>`) or `--data-root "<path>"`.
3. **Dedicated `CODEX_HOME` (fresh or relocated via `--link-codex-home`) with file-backed credentials & telemetry opt-out (UTF-8 WITHOUT BOM):**
   - PowerShell 5.1's `Set-Content -Encoding UTF8` writes a UTF-8 BOM (`EF BB BF`) that breaks `ChatGPT.exe`'s JS TOML parser (`Invalid TOML document`). Always write `config.toml` via `System.Text.UTF8Encoding($false)` and verify `hasBOM = False`.
   - Required `config.toml` keys:
     ```toml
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
   - When relocating an already-authenticated Codex directory discovered on disk, pass `--link-codex-home "<existingPath>"` to `multi-gpt add` (creates an NTFS junction at `<dataDir>\.codex` so `auth.json`, `sessions/`, and history are preserved without re-logging in), and ensure its `config.toml` includes the required settings above (UTF-8 without BOM).
4. **Environment variables & Chromium privacy flags on every launch (`open`, `codex`, `codex://`):**
   - Drop inherited `CODEX_*`, `OPENAI_*`, `CHATGPT_*`, `OTEL_*`.
   - Set `CODEX_DISABLE_ANALYTICS=1`, `OPENAI_TELEMETRY_DISABLED=1`, `OTEL_SDK_DISABLED=true`, `OTEL_TRACES_EXPORTER=none`, `OTEL_METRICS_EXPORTER=none`, `OTEL_LOGS_EXPORTER=none`, `DO_NOT_TRACK=1`.
   - Pass `--disable-crash-reporter --no-pings` to `chatgpt-desktop.exe`.
5. **Dedicated Start Menu shortcut (`.lnk`) & terminal shims:**
   - Every instance **MUST** have a dedicated Start Menu shortcut in `%APPDATA%\Microsoft\Windows\Start Menu\Programs\<Display Name>.lnk` with its colored `icon.ico` and `AppUserModelID = MultiGPT.<id>` (`multi-gpt add` creates and tags this automatically — always verify it exists).
   - Terminal shims (`codex-<id>.cmd`) are written to both `%USERPROFILE%\.multi-gpt\bin` and `%USERPROFILE%\.local\bin` (when present) so already-open Windows Terminal sessions pick up new commands immediately.
6. **Global bundled-plugin protection & in-app browser verification (CRITICAL on Windows):**
   - Files inside `C:\Program Files\WindowsApps\OpenAI.Codex_*` carry the Windows Store EFS `Encrypted` attribute. On Windows Home / EFS-disabled drives, `OpenAI.Codex`'s built-in plugin copy (`CopyFileEx`) fails with `errno 6000` (`ERROR_ENCRYPTION_FAILED`), leaving `<CODEX_HOME>\plugins\cache\openai-bundled\` empty and breaking both `browser@openai-bundled` (in-app browser) and `codex-app-tools@openai-bundled` across **both** the default profile and isolated profiles.
   - `multi-gpt add` (v1.3.0+) automatically materializes `openai-bundled` via plain-byte copy + `codex app-server` (`repair-codex-bundled-plugins.ps1`) and writes `<CODEX_HOME>\AGENTS.md` instructing Codex Desktop to use `node_repl` (`browser@openai-bundled`) instead of synced Claude Desktop/Cowork `mcp__Claude_Browser__*` skills.
   - The agent **MUST actively verify** that the error did not happen using `multi-gpt verify-plugins <id>` during each instance setup and globally (`multi-gpt repair-plugins` + `multi-gpt verify-plugins`) in Step 4.

### 1.2 Multi-Claude (Claude Desktop + Claude Code)
Every Claude profile created by the agent **MUST** enforce all of the following:
1. **Base isolation via [`thomasog/multi-claude`](https://github.com/thomasog/multi-claude):**
   - Keeps the default Claude Desktop untouched as Instance 1.
   - Creates each profile with `--claude-code own` so both Electron `--user-data-dir` and `CLAUDE_CONFIG_DIR` (`<dataDir>\.claude`) are strictly isolated per account.
2. **Maximum telemetry opt-out & optional relocation via `scripts\configure-claude-privacy.ps1`:**
   - Non-destructively merges Claude's full telemetry opt-out env block into `<dataDir>\.claude\settings.json` (UTF-8 without BOM):
     - `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1`
     - `DISABLE_TELEMETRY=1`
     - `DISABLE_ERROR_REPORTING=1`
     - `DISABLE_BUG_COMMAND=1`
     - `CLAUDE_CODE_DISABLE_FEEDBACK_SURVEY=1`
     - `CLAUDE_CODE_SEND_FEEDBACK=0`
     - `OTEL_SDK_DISABLED=true`
     - `DO_NOT_TRACK=1`
   - Supports optional secondary drive placement (`-Drive <X>` via NTFS junction) and relocating an already-authenticated `.claude` folder discovered on disk (`-LinkExistingConfigDir "<path>"` via NTFS junction so existing credentials, history, logs, and token counts are preserved without re-authenticating).
   - Writes `profile.json` metadata (`name`, `displayName`, `color`, `dataDir`) so `Multi-Claude Router` displays the user's exact label and color.
3. **Dedicated Start Menu shortcut (`.lnk`) for EVERY Claude instance (MANDATORY):**
   - `multi-claude add` creates `%APPDATA%\Microsoft\Windows\Start Menu\Programs\Claude <id>.lnk` with its colored `icon.ico` and `AppUserModelID = MultiClaude.<id>`.
   - If the user's chosen `<Display Name>` differs from `Claude <id>`, the agent **MUST rename the Start Menu `.lnk`** to `%APPDATA%\Microsoft\Windows\Start Menu\Programs\<Display Name>.lnk` (preserving its `AppUserModelID`, target, and colored icon) and verify it exists before moving on.

### 1.3 Universal Safety Rules (Both GPT and Claude)
- **NEVER launch Desktop GUI windows from the agent's shell:** Windows agent runners often run on an isolated desktop (`WinSta0\exebox-*`). Launching `ChatGPT.exe`, `claude.exe`, or `.lnk` shortcuts from the agent shell traps Electron windows on that hidden desktop holding the single-instance lock, making clicks in the user's real Start Menu silently fail. **Always let the user open Start Menu shortcuts directly on their own desktop.**
- **NEVER print tokens or secrets:** Never print `access_token`, `refresh_token`, `id_token`, API keys, or OAuth callback URLs containing session secrets in chat or logs. When verifying credentials, decode **only** `email`, plan/tier, and expiry status.
- **NEVER forge Windows `UserChoice` hashes:** Use only documented registry registrations (`HKCU\Software\Classes`, `HKCU\Software\RegisteredApplications`, `SHChangeNotify`) and direct the user to `ms-settings:defaultapps` when Windows 11 requires user confirmation.

---

## 2. Mandatory Interactive Onboarding Workflow

Follow this exact step-by-step workflow with the user.

### Step 0 — Scan All Drives for Existing Authenticated Accounts (ALWAYS FIRST)
**Before asking setup questions or creating new profiles**, scan all local drives (read-only) for already-authenticated ChatGPT/Codex (`auth.json`) and Claude (`.credentials.json`) folders with valid or refreshable tokens:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\discover-accounts.ps1 -Json
```

1. **Present the discovered accounts cleanly in a table** (`Client | Role | Email | Plan | Token Status | Path`) — **never printing any tokens or secrets**.
2. **Ask the user to confirm and choose scope:**
   - **If authenticated accounts were found:**
     - Ask if these are the accounts they want to configure, and which one(s) are their **primary/default** accounts (Instance 1, left untouched).
     - Explain that any other discovered account can be **relocated / linked directly** into an isolated desktop instance (preserving its existing valid token, sessions, and logs without needing to sign in again).
     - Ask which discovered accounts they want to relocate, whether they also want to **add additional new accounts**, and confirm whether they want to configure **Multi-Claude**, **Multi-GPT**, or **both**.
   - **If no existing accounts were found:**
     - Let the user know no authenticated folders were found on disk, and ask:
       ```text
       Which desktop client would you like to configure?
       1. Multi-Claude (Claude Desktop + Claude Code)
       2. Multi-GPT (ChatGPT Desktop + Codex CLI)
       3. Both (Multi-Claude and Multi-GPT)
       ```

> If the user chooses **Both**, complete one client's instance loop first (or let them choose the order), then run the exact same loop for the second client, and finalize both at the end.

---

### Step 1 — Preflight, Base Install & Mandatory Upfront Notices
1. Run read-only checks for the selected client(s):
   - Available drives: `Get-PSDrive -PSProvider FileSystem | Select-Object Name, Free`.
   - **If Multi-GPT:** confirm `OpenAI.Codex` (`Get-AppxPackage -Name OpenAI.Codex`), `%LOCALAPPDATA%\Microsoft\WindowsApps\chatgpt-desktop.exe`, `codex --version`, and existing profiles in `%USERPROFILE%\.multi-gpt\profiles`. Install/update with:
     ```powershell
     powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1
     ```
   - **If Multi-Claude:** confirm `Claude` (`Get-AppxPackage -Name Claude`), `multi-claude` availability (if missing, install via `irm https://raw.githubusercontent.com/thomasog/multi-claude/main/install.ps1 | iex`), and existing profiles in `%USERPROFILE%\.multi-claude\profiles`.
2. Tell the user that **Instance 1** is their existing default desktop app (left untouched), and deliver the **mandatory upfront notice(s)** for the chosen client(s) **before** creating the first profile:
   - **Mandatory notice as soon as Multi-Claude setup starts:**
     Inform the user right away that **OAuth sign-in flows on Claude Desktop require the fallback helper (`Multi-Claude Router`)** so `claude://` browser callbacks route to the selected isolated profile instead of the primary Claude app. Tell them:
     - If the OAuth redirect does not show **Multi-Claude Router** (or jumps straight to the default Claude app), run the fallback reset command:
       ```powershell
       powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\register-claude-router.ps1
       ```
       (and confirm `CLAUDE` → **Multi-Claude Router** in `Win + R` → `ms-settings:defaultapps` → *Choose defaults by link type*).
     - **If the reset command still does not make Multi-Claude Router appear, let the agent know in chat** so the agent can inspect the Windows protocol association (`AssocQueryString`) and fix it (or help sign in via email code instead).
   - **Mandatory notice as soon as Multi-GPT setup starts:**
     Inform the user right away that **CLI `--device-auth` authentication only binds one account/workspace type at a time (either Personal OR Business/Team)**. Switching between Personal and Business/Team on that profile later requires **generating a new token** (re-running `codex-<id> login --device-auth` and selecting the other workspace — or signing out in the Desktop app and signing in via regular browser OAuth one profile at a time).
3. Begin the per-instance loop at **Instance 2** (or the next unused index).

---

### Step 2 — Per-Instance Interactive Loop (Relocate Discovered OR Add New)

Repeat **2A through 2D** for each instance (`Instance 2`, `Instance 3`, `Instance 4`, ...) — first walking through any discovered accounts the user chose to **relocate**, then continuing for any **new/additional accounts** until the user says they are finished (`done` / `stop` / `finish` / `that's all`).

#### 2A. Ask for Instance Details
Use the exact same core questions for both clients (localized to the user's language if needed). If this iteration is relocating a discovered account from Step 0, pre-suggest the discovered email/label in the prompt:

For **Multi-GPT**:
```text
For ChatGPT instance <N> [optional: relocating <email> from <path>]:
- App display name: (suggested: ChatGPT (<email or label>))
- Icon color (hex, e.g. #990f0f, #990f84, #140f99, #ccad00, or color name):
- Install drive (available: C:, D:, ... — default: C:):

(Reply "done" / "stop" / "finish" when all ChatGPT accounts are configured.)
```

For **Multi-Claude**:
```text
For Claude instance <N> [optional: relocating <email> from <path>]:
- App display name: (suggested: Claude (<email or label>))
- Icon color (hex, e.g. #5B3A8E, #609c00, #140f99, #ccad00, or color name):
- Install drive (available: C:, D:, ... — default: C:):
- Optional: existing .claude config folder to link (auto-filled when relocating, or leave blank for a fresh isolated folder):

(Reply "done" / "stop" / "finish" when all Claude accounts are configured.)
```

> When the user says they are finished, exit the loop (moving to the second client if they chose **Both**, or straight to **Step 3 — OAuth Fallback Router & Final Audit**).

#### 2B. Create, Harden & Create Start Menu Shortcut for the Instance

Derive a clean, unique CLI `<id>` (`^[A-Za-z0-9_-]{1,32}$`) from the display name.

- **If Multi-GPT:**
  - **Fresh account:**
    ```powershell
    multi-gpt add <id> --color <hex> --display-name "<Display Name>" --drive <Drive>
    ```
  - **Relocating an existing discovered Codex folder:**
    ```powershell
    multi-gpt add <id> --color <hex> --display-name "<Display Name>" --drive <Drive> --link-codex-home "<discoveredPath>"
    ```
    *(If the relocated folder already had a `config.toml`, verify non-destructively that it is UTF-8 without BOM and includes `cli_auth_credentials_store = "file"`, `mcp_oauth_credentials_store = "file"`, `[windows] sandbox = "unelevated"`, and telemetry opt-out settings.)*
  - *(Use `--data-root "<path>"` if the user supplied a custom directory path.)*
  - **Verify Start Menu shortcut, files & bundled plugins (MANDATORY per-instance check):**
    - Confirm `%APPDATA%\Microsoft\Windows\Start Menu\Programs\<Display Name>.lnk` exists (with colored `icon.ico` and `AppUserModelID = MultiGPT.<id>`), plus `profile.json`, `config.toml` (`hasBOM = False`), `AGENTS.md`, and `codex-<id>.cmd`.
    - Run `multi-gpt verify-plugins <id>` to actively confirm `browser@openai-bundled`, `codex-app-tools@openai-bundled`, `browser-service.mjs`, and `AGENTS.md` all `[PASS]` (proving the WindowsApps EFS `errno 6000` error did not occur). If it exits non-zero, immediately run `multi-gpt repair-plugins <id>` and confirm exit code `0` before moving on.

- **If Multi-Claude:**
  ```powershell
  multi-claude add <id> --color <hex> --claude-code own
  powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\configure-claude-privacy.ps1 `
    -Profile <id> -Color <hex> -DisplayName "<Display Name>" -Drive <Drive>
  ```
  *(When relocating a discovered Claude account — or when the user provides an existing `.claude` folder — add `-LinkExistingConfigDir "<discoveredPath>"` so existing credentials, history, logs, and token counts stay intact.)*
  - **Mandatory Start Menu shortcut check:** confirm the Start Menu `.lnk` exists in `%APPDATA%\Microsoft\Windows\Start Menu\Programs\`. If `multi-claude add` created `Claude <id>.lnk` and `<Display Name>` differs from `Claude <id>`, rename it to `<Display Name>.lnk` so the Start Menu entry matches the user's chosen display name (keeping its colored `icon.ico` and `AppUserModelID = MultiClaude.<id>`).
  - Verify `<dataDir>\.claude\settings.json` contains the 8 telemetry opt-out env vars (`hasBOM = False`) and `profile.json` exists.

#### 2C. Authenticate (or Verify Relocated Credentials)

- **If Multi-GPT:**
  - **If relocated from an existing folder with a valid token:**
    Run `codex-<id> login status` and decode **ONLY** `email` and `chatgpt_plan_type` from `<codexDir>\auth.json` (never printing tokens). If already valid, confirm `✓ <Display Name> relocated and verified as <email> (plan: <plan>) — no re-login needed!` and skip `--device-auth`.
  - **If fresh (or relocated token expired/invalid) — CLI `--device-auth` flow:**
    1. Launch login in the **background** (non-blocking):
       ```powershell
       powershell -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\.multi-gpt\app\multi-gpt.ps1" codex <id> login --device-auth
       ```
    2. Read the initial output to extract:
       - **URL:** `https://auth.openai.com/codex/device`
       - **One-time code:** `XXXX-XXXX` (expires in 15 minutes)
    3. **Send both the clickable URL and code directly in chat:**
       ```text
       Sign-in for ChatGPT instance <N> — <Display Name> (`codex-<id>`):
       - Link: https://auth.openai.com/codex/device
       - Code: `XXXX-XXXX`

       Tip: open in an incognito/private window or the matching browser profile to avoid cookie mix-ups. Let me know once you finish (or wait for automatic confirmation here).
       ```
    4. When the background task exits with code `0` (or the user confirms):
       - Run `codex-<id> login status`.
       - Decode **ONLY** `email` and `chatgpt_plan_type` from `<codexDir>\auth.json` (**never print tokens**).
       - Confirm: `✓ <Display Name> signed in as <email> (plan: <plan>)`.
       - If the wrong account was authorized, offer `codex-<id> logout` and re-run `--device-auth`.

- **If Multi-Claude:**
  - **If relocated from an existing `.claude` folder with a valid token:**
    Confirm the relocated `.claude` junction is active so Claude Code (`multi-claude code <id>`) already inherits the existing session, history, and logs. Remind the user that Claude Desktop's webview still needs its one-time sign-in when they first click the Start Menu shortcut `<Display Name>` on their desktop (via email code or **Multi-Claude Router** OAuth).
  - **If fresh:**
    Explain clearly that the user should open the Start Menu shortcut `<Display Name>` directly on their desktop (do **not** launch it from the agent shell) and sign in via:
    - **Email verification code** (fastest, works immediately without OAuth redirects), **or**
    - **Browser OAuth** using **Multi-Claude Router** (configured in Step 3 below).
  - Remind them they can run `multi-claude code <id>` in their terminal for Claude Code CLI on that profile.

#### 2D. Advance to Next Instance
Increment `<N>` to `<N + 1>` and return to **2A** until all selected relocated accounts and any additional new accounts are configured and the user says to finish.

---

### Step 3 — OAuth Fallback Router Setup, Verification & Reset Protocol

Every time you finish configuring accounts — or whenever the user reports that OAuth login redirects straight to the primary desktop app instead of opening the fallback picker — you **MUST** handle the Windows protocol router:

#### 3A. Register (or Reset) the Fallback Router
Run the registration script(s) for the configured client(s):

- **For Multi-Claude (`claude://`):**
  ```powershell
  powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\register-claude-router.ps1
  ```
- **For Multi-GPT (`codex://`):**
  ```powershell
  powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\register-codex-router.ps1
  ```

#### 3B. Inspect `Resolved ProgId` and Guide Windows 11 Confirmation
Both scripts inspect Windows' active protocol association via `AssocQueryString` and print:
- `Resolved ProgId:`
- `Resolved Command:`

Check the result:
- **If `Resolved ProgId` is `MultiClaude.URL` (or `MultiGPT.URL`):** the fallback router is active and ready.
- **If `Resolved ProgId` is NOT `MultiClaude.URL` / `MultiGPT.URL`** (common on Windows 11 because signed `UserChoice` prevents scripts from silently overriding an existing default, or after an MSIX app auto-update):
  1. Tell the user clearly that Windows 11 requires one manual click to lock in the fallback handler.
  2. Give them the exact 3-step confirmation:
     - Press **`Win + R`**, type **`ms-settings:defaultapps`**, press **Enter**.
     - Scroll down and click **Choose defaults by link type**.
     - Search **`CLAUDE`** (or **`CODEX`**) → select **Multi-Claude Router** (or **Multi-GPT Router**) → click **Set default**.
  3. **Always give the user the standalone reset command** so they can recover anytime an MSIX auto-update breaks the fallback later — and tell them to report back in chat if the command still doesn't restore the picker:
     - Claude reset: `powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\register-claude-router.ps1`
     - GPT reset: `powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\register-codex-router.ps1`
  4. If the user still cannot trigger the OAuth callback (e.g. a browser cached *"Always open Claude"*), remind them that **Claude email-code sign-in** and **Codex `codex-<id> login --device-auth`** bypass protocol callbacks completely.

---

### Step 4 — Final Audit & Summary

1. **Global bundled-plugin repair & active verification gate (MANDATORY when Multi-GPT was configured):**
   - Run the global repair across `(default)` AND every isolated profile (so even the user's primary ChatGPT Desktop is protected from WindowsApps EFS `errno 6000` and synced Claude `mcp__Claude_Browser__*` skills):
     ```powershell
     multi-gpt repair-plugins
     ```
   - Then run the strict read-only verification gate and **require exit code `0` (`[PASS]` on every profile)**:
     ```powershell
     multi-gpt verify-plugins
     ```
   - If any profile prints `[FAIL]`, diagnose and re-run `multi-gpt repair-plugins` until every profile passes — never finish onboarding with broken bundled plugins.
2. **Audit configured profiles:**
   - **Multi-GPT:** Run `multi-gpt doctor` and `multi-gpt list`. Confirm `Bundled plugins` shows `ok` for `(default)` and every profile, Start Menu `.lnk` exists in `%APPDATA%\Microsoft\Windows\Start Menu\Programs\` with exact `<Display Name>` + `AppUserModelID = MultiGPT.<id>`, `icon.ico`, `config.toml` (`hasBOM = False`, `cli_auth_credentials_store = "file"`, `[windows] sandbox = "unelevated"`, analytics/feedback/otel disabled), `AGENTS.md`, and `codex-<id> login status`.
   - **Multi-Claude:** Run `multi-claude doctor` and `multi-claude list`. Verify for every profile: Start Menu `.lnk` exists in `%APPDATA%\Microsoft\Windows\Start Menu\Programs\` with exact `<Display Name>` + colored `icon.ico` + `AppUserModelID = MultiClaude.<id>`, `<dataDir>\.claude\settings.json` has all 8 telemetry opt-out env vars (`hasBOM = False`), and `profile.json` exists for `Multi-Claude Router`.
3. **Do NOT launch Desktop GUI windows from the agent shell.**
4. **Deliver a concise final summary table** showing:
   - `Client | Instance | Display Name | Start Menu Shortcut | Color | Account / Status | Data Path | Terminal Command`
5. Include quick reminders:
   - Open the Start Menu shortcuts directly on the desktop and pin the colored icons to the taskbar.
   - Run simultaneous terminals via `codex-<id>` and/or `multi-claude code <id>`.
   - For ChatGPT workspace switching (Business/Team ↔ Personal): `--device-auth` binds one account/workspace type at a time; switching requires generating a new token (`codex-<id> login --device-auth`).
   - Keep the fallback router reset command handy in case a Windows MSIX auto-update resets `claude://` or `codex://` (and notify the agent in chat if the reset command does not restore the picker).
