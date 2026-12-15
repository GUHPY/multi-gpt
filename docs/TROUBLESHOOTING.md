# Troubleshooting & Known Limitations

Every edge case encountered while building and running `multi-gpt` on Windows, with root causes and verified solutions.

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

### `codex://` links stop opening Multi-GPT Router after an app update
- **Cause:** MSIX app updates can reset Windows' `UserChoice` for the `codex://` protocol back to the default package.
- **Fix:** Re-run `powershell -ExecutionPolicy Bypass -File .\scripts\register-codex-router.ps1`, then set **Multi-GPT Router** as default under `Win + R` → `ms-settings:defaultapps` → *Choose defaults by link type* → `CODEX`.
