# AGENTS.md

When a user asks you to install, configure, isolate, or add ChatGPT Desktop + Codex CLI accounts using this repository, **read and follow [AGENT-INSTRUCTIONS.md](AGENT-INSTRUCTIONS.md) completely** before running any commands.

Non-negotiable rules:
- Always isolate **`CODEX_HOME`**, **`--user-data-dir`**, and **`CODEX_ELECTRON_USER_DATA_PATH`** together.
- Always write `config.toml` as **UTF-8 without BOM** with `cli_auth_credentials_store = "file"`, `mcp_oauth_credentials_store = "file"`, `[windows] sandbox = "unelevated"`, and telemetry/analytics/feedback/OTEL disabled.
- Always run the interactive per-instance loop (asking for display name, icon color, and install drive for Instance 2, 3, ...), authenticating each account via `codex-<id> login --device-auth` and sending the clickable link + one-time code in chat until the user says they are done.
- **Never** launch GUI shortcuts from an isolated agent desktop (it locks Electron invisibly) and **never** print OAuth tokens or secrets from `auth.json`.
- Reply in the user's preferred language.
