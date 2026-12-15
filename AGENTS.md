# Agent Entrypoint — Multi Desktop Clients for GPT and Claude

When a user asks you to set up, expand, or repair multiple isolated **ChatGPT Desktop (`OpenAI.Codex`) + Codex CLI** and/or **Claude Desktop + Claude Code** accounts on Windows, read and strictly follow **[`AGENT-INSTRUCTIONS.md`](AGENT-INSTRUCTIONS.md)**.

## Core Rules Summary
1. **Start onboarding by asking which client(s) the user wants to configure:** **Multi-Claude**, **Multi-GPT**, or **both**.
2. **Deliver mandatory upfront notices as soon as each client's setup begins:**
   - **Multi-Claude start notice:** warn the user that OAuth sign-in flows require the fallback helper (`Multi-Claude Router`); if the fallback redirect does not show Multi-Claude, have them run `powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\register-claude-router.ps1`, and if that command still does not work, have them report back in chat.
   - **Multi-GPT start notice:** warn the user that `--device-auth` binds only one workspace/account type at a time (**Personal OR Business/Team**), and switching between them later requires generating a new token (`codex-<id> login --device-auth`).
3. **Run the same interactive per-instance loop** for each chosen client (`Instance 2`, `Instance 3`, ...), asking for **App display name**, **Icon color**, and **Install drive** (plus optional existing `.claude` folder link for Claude), repeating until the user says they are done.
4. **Maximum isolation & telemetry opt-out:**
   - **ChatGPT / Codex:** enforce `CODEX_ELECTRON_USER_DATA_PATH` + `--user-data-dir` + `CODEX_HOME`, file-backed auth, `[windows] sandbox = "unelevated"`, telemetry/analytics/feedback/OTEL disabled, UTF-8 without BOM `config.toml`, and `codex-<id>` shims in both `~/.multi-gpt/bin` and `~/.local/bin`.
   - **Claude:** install `thomasog/multi-claude` with `--claude-code own` and run `scripts\configure-claude-privacy.ps1` to apply Claude's full 8-variable telemetry opt-out, optional secondary drive / `.claude` junction, and `profile.json` router metadata.
5. **ChatGPT CLI authentication:** run `codex-<id> login --device-auth` in the background and send the clickable URL (`https://auth.openai.com/codex/device`) + one-time code directly in chat; verify email/plan without ever printing tokens.
6. **OAuth fallback routers (`claude://` & `codex://`):** register/reset with `scripts\register-claude-router.ps1` and/or `scripts\register-codex-router.ps1`, inspect `Resolved ProgId`, guide the user through `Win + R` → `ms-settings:defaultapps` when Windows 11 requires confirmation, and always provide the reset command for recovery after MSIX auto-updates.
7. **Never launch GUI apps from an isolated agent desktop:** let the user click Start Menu shortcuts directly on their interactive desktop.
