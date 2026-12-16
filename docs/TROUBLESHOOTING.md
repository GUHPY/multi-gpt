# Troubleshooting & Known Limitations

Every edge case encountered while building and running isolated ChatGPT Desktop (`multi-gpt`) and Claude Desktop (`multi-claude`) profiles on Windows, with root causes and verified solutions.

---

### Clicking a profile shortcut opens nothing (or exits immediately)
- **Cause:** The profile was launched earlier from an isolated/non-interactive desktop (such as an AI agent's sandbox desktop `WinSta0\exebox-*`), leaving an invisible `ChatGPT.exe` holding Electron's single-instance lock.
- **Fix:** Stop any `ChatGPT.exe` processes matching that profile's `--user-data-dir`, then launch the Start Menu shortcut directly from your interactive Windows desktop.

### Isolated profile still shows the default app's saved accounts ("Welcome back")
- **Cause:** Launching with `--user-data-dir` alone is insufficient; `OpenAI.Codex` overrides `app.setPath("userData", ...)` to `%APPDATA%\Codex` unless `CODEX_ELECTRON_USER_DATA_PATH` is also set.
- **Fix:** Ensure you are running `multi-gpt.ps1` v1.1.0+ (which sets `CODEX_ELECTRON_USER_DATA_PATH` to `<dataDir>\web`), close the profile completely, and reopen it from its Start Menu shortcut.

### `Invalid TOML document` in Desktop logs (`ï»¿# ...`)
- **Cause:** Editing or creating `config.toml` with PowerShell 5.1 `Set-Content -Encoding UTF8` writes a UTF-8 BOM (`EF BB BF`), which `ChatGPT.exe`'s JS TOML parser rejects.
- **Fix:** Rewrite `config.toml` as UTF-8 **without BOM** (`[IO.File]::WriteAllText($path, $content, New-Object System.Text.UTF8Encoding $false)`). `multi-gpt.ps1` does this automatically.

### Banner: "Windows setup was not completed" / "Continue without administrator access"
- **Cause:** Fresh `CODEX_HOME` profiles without `[windows] sandbox = "unelevated"` attempt elevated Windows Sandbox setup.
- **Fix:** Ensure `config.toml` includes:
  ```toml
  [windows]
  sandbox = "unelevated"
  ```
  (Preconfigured automatically by `multi-gpt` v1.1.0+.)

### `codex-<id>` not recognized in an already-open terminal
- **Cause:** Updating `HKCU\Environment\Path` does not reload the environment block of already-running Windows Terminal or Explorer processes (especially when updated from a different desktop session).
- **Fix:** `install.ps1` and `multi-gpt.ps1` also mirror `multi-gpt.cmd` and `codex-<id>.cmd` into `%USERPROFILE%\.local\bin` if that folder exists. Otherwise, open a fresh terminal after restarting Explorer/Windows Terminal.

### "Unable to switch workspaces" (`HTTP 401 Unauthorized`) between Business/Team and Personal
- **Cause:** OAuth tokens issued through `codex login --device-auth` are scoped to the single workspace selected during device authentication; calling `accountSession/switch` returns `Workspace switch was rejected (HTTP 401 Unauthorized)`.
- **Fix:**
  - **Quick switch:** run `codex-<id> login --device-auth` and select the other workspace in the browser during authorization, then reopen the profile.
  - **In-app switching:** sign out inside the profile and sign in via the regular browser OAuth flow (one profile at a time so localhost callback port `1455` does not collide; use an incognito/private browser window to avoid cookie mix-ups).

### Clicking a Windows notification body focuses the default ChatGPT window
- **Cause:** Windows MSIX packages bind `ToastNotificationManager` (WinRT) to the single package-level `AppUserModelID` (`OpenAI.Codex_2p2nqsd0c76g0!App`), ignoring per-window `AppUserModelID` tags.
- **Behavior:** Action buttons on the toast (`action` / `reply`) still route to the exact profile that created the notification; only clicking the toast body activates the default package window. Use the notification buttons or the colored taskbar icon to focus a specific profile.

### Only one ChatGPT icon appears in the Windows system tray
- **Cause:** `ChatGPT.exe` passes a fixed GUID to Electron's `new Tray(icon, guid)` on Windows, so Windows deduplicates all instances into one tray slot.
- **Behavior:** Use the separate colored taskbar buttons (`MultiGPT.<id>`) to distinguish and switch between running profiles.

### In-app browser tools missing / `failed to load plugin: plugin is not installed` (`openai-bundled`)
- **Cause (two independent issues on Windows):**
  1. **Windows MSIX EFS copy failure (`errno 6000` / `ERROR_ENCRYPTION_FAILED`):** Files under `C:\Program Files\WindowsApps\OpenAI.Codex_*` carry the Windows Store EFS Encrypted attribute. When ChatGPT Desktop copies `app\resources\plugins\openai-bundled` via `CopyFileEx`, Windows Home / EFS-disabled volumes fail with `errno 6000`, leaving `<CODEX_HOME>\plugins\cache\openai-bundled\` empty (`browser@openai-bundled` and `codex-app-tools@openai-bundled` never install, so `node_repl` disables its browser backend). This affects both the default `~/.codex` profile and isolated `multi-gpt` profiles.
  2. **Synced Claude Desktop / Cowork skills:** If external-agent skill sync copied Claude's `built-in-browser` / `chrome-browser` skills into `~/.agents/skills/synced/`, Codex agents may look for Claude's `mcp__Claude_Browser__*` tools instead of Codex's native `node_repl` (`js`) tool + `browser@openai-bundled` plugin.
- **Fix:**
  `multi-gpt add` (v1.3.0+) runs this repair automatically for new profiles. To repair `(default)` and all existing profiles globally (and actively verify them):
  ```powershell
  multi-gpt repair-plugins
  multi-gpt verify-plugins
  ```
  *(Or run `powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\repair-codex-bundled-plugins.ps1` directly from the repo.)*
  Then restart any open ChatGPT Desktop window so `node_repl` picks up the installed `browser@openai-bundled` plugin. Re-run `multi-gpt repair-plugins` after future ChatGPT Desktop MSIX updates if `multi-gpt doctor` reports missing bundled plugins.

### Clicking the in-app Update icon closes the primary instance or does not update isolated profiles
- **Cause:** Both ChatGPT Desktop (`OpenAI.Codex`) and Claude Desktop (`Claude`) are Windows **MSIX / Microsoft Store** packages shared by the default app and every isolated profile. Triggering an in-app update runs the Windows MSIX updater against the shared package (`OpenAI.Codex_*` / `Claude_*`), which closes the primary instance, cannot swap the package folder cleanly while other isolated instances are still running, and only auto-relaunches the default instance afterward.
- **Fix:**
  1. Close all isolated instances before updating, then update from the primary app or Microsoft Store.
  2. Reopen your isolated Start Menu shortcuts afterward — because both `multi-gpt` (`chatgpt-desktop.exe`) and `multi-claude` resolve the installed MSIX package dynamically, every isolated profile automatically runs on the new version with no reinstall needed.
  3. If the MSIX update resets `codex://` or `claude://`, re-run `scripts/register-codex-router.ps1` or `scripts/register-claude-router.ps1`.

### `codex://` or `claude://` links stop opening the Fallback Router after an app update
- **Cause:** Windows MSIX auto-updates (for either ChatGPT Desktop or Claude Desktop) can reset Windows' `UserChoice` for `codex://` or `claude://` back to the primary app, or a browser may have saved *"Always open"* directly to the default package.
- **Fix:**
  1. Run the matching reset script:
     ```powershell
     # Reset Multi-Claude Router (claude://)
     powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\register-claude-router.ps1

     # Reset Multi-GPT Router (codex://)
     powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\register-codex-router.ps1
     ```
  2. Check the `Resolved ProgId:` output. If it is not `MultiClaude.URL` / `MultiGPT.URL`, press `Win + R` → `ms-settings:defaultapps` → **Choose defaults by link type** → search `CLAUDE` or `CODEX` → select **Multi-Claude Router** / **Multi-GPT Router** → **Set default**.
  3. **Alternative sign-in without protocol callbacks:** on Claude Desktop, choose **Continue with email** (one-time email code); on ChatGPT / Codex, use `codex-<id> login --device-auth`.

### All running Claude Desktop instances show identical monochrome icons in the system tray
- **Cause:** Claude Desktop's MSIX package renders a single bundled monochrome tray icon across instances.
- **Behavior:** Use the separate colored taskbar buttons (`MultiClaude.<id>`) to tell running Claude profiles apart.
