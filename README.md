# multi-gpt

**Run multiple fully isolated ChatGPT Desktop (`OpenAI.Codex`) and Codex CLI accounts side by side on Windows.**

Each profile gets:

- **Isolated Electron & browser state** (`--user-data-dir` + `CODEX_ELECTRON_USER_DATA_PATH`) stored outside `%APPDATA%` / `%LOCALAPPDATA%` to avoid MSIX virtualization.
- **Isolated `CODEX_HOME` with file-backed credentials** (`cli_auth_credentials_store = "file"` and `mcp_oauth_credentials_store = "file"`) so multiple **Codex CLI terminals** and Desktop instances run simultaneously, already authenticated, with no Windows Credential Manager collisions.
- **Telemetry, analytics, feedback, and OpenTelemetry (OTEL) disabled** via `config.toml` (UTF-8 without BOM), sanitized environment variables, and Chromium launch flags (`--disable-crash-reporter --no-pings`).
- **Preconfigured unelevated Windows sandbox** (`[windows] sandbox = "unelevated"`) to avoid repeated UAC / setup-interrupted banners on fresh profiles.
- **Custom display name, custom install drive/root, colored badge icon, and separate taskbar button** (`AppUserModelID` `MultiGPT.<id>`) generated from the official installed white glyph — no patched binaries, so official app updates keep working automatically.
- **Dynamic `codex://` protocol fallback router (`Multi-GPT Router`)** to pick which profile receives browser OAuth callbacks or deep links.
- **Turnkey AI-agent setup guide** ([AGENT-INSTRUCTIONS.md](AGENT-INSTRUCTIONS.md)) so any coding agent can interactively create, isolate, and authenticate all of your accounts via `codex-<id> login --device-auth`.

---

## AI-Assisted Setup (Recommended)

Clone this repository and ask your coding agent:

> *"Read `AGENT-INSTRUCTIONS.md` and set up multi-gpt on my PC."*

The agent will install `multi-gpt`, ask you for the **display name**, **icon color**, and **install drive** for each additional instance (Instance 2, Instance 3, ...), run `codex-<id> login --device-auth`, send you the clickable link and one-time code in chat, verify each account, and repeat until you say you're done.

---

## Requirements

- **Windows 10 or 11** (Windows PowerShell 5.1, zero external dependencies, no admin rights required)
- **ChatGPT Desktop (`OpenAI.Codex`)** installed with the `chatgpt-desktop.exe` app execution alias
- **Codex CLI** (`codex` on `PATH`, or the bundled `codex.exe` inside `OpenAI.Codex`)

## Manual Installation

```powershell
git clone https://github.com/GUHPY/multi-gpt.git
cd multi-gpt
powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1
```

Register the dynamic `codex://` protocol fallback router:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\register-codex-router.ps1
```

## Commands

```powershell
# Create or update isolated profiles (custom color, display name, and drive/root)
multi-gpt add work     --color 140f99 --display-name "ChatGPT (work@example.com)" --drive C
multi-gpt add personal --color 990f0f --display-name "ChatGPT (personal)"         --drive D
multi-gpt add team     --color ccad00 --display-name "ChatGPT (team)"             --data-root "E:\multi-gpt"

# List profiles, Desktop running state, Codex auth state, and data paths
multi-gpt list

# Authenticate each profile via CLI (recommended: --device-auth avoids browser cookie/port 1455 conflicts)
codex-work login --device-auth
codex-personal login --device-auth
codex-team login --device-auth

# Run multiple Codex CLI terminals simultaneously on different accounts
codex-work
codex-personal
codex-team
# or: multi-gpt codex <id> [arguments]

# Inspect installation, profiles, open windows, and taskbar IDs
multi-gpt doctor

# Remove Start menu shortcut and terminal shims (keeps profile data on disk)
multi-gpt remove <id>
```

## Repository Structure

```text
multi-gpt/
├── AGENTS.md                        # Automatic entrypoint for coding agents
├── AGENT-INSTRUCTIONS.md            # Complete interactive setup & auth protocol for AI agents
├── install.ps1                      # Installs multi-gpt into %USERPROFILE%\.multi-gpt + PATH + ~/.local/bin
├── src/windows/
│   ├── multi-gpt.ps1                # Main CLI (add, list, open, codex, remove, doctor)
│   ├── MultiGpt.cs                  # C# interop (AppUserModelID taskbar tagging, .ico badges, .lnk, PATH)
│   ├── Import-Interop.ps1           # Add-Type loader for MultiGpt.cs
│   └── codex-url-router.ps1         # Dynamic WinForms fallback router for codex:// links
├── scripts/
│   └── register-codex-router.ps1    # Registers Multi-GPT Router (MultiGPT.URL) in HKCU
└── docs/
    ├── HOW-IT-WORKS.md              # Technical internals: isolation, telemetry opt-out, icons, protocol router
    └── TROUBLESHOOTING.md           # Known pitfalls, root causes, and verified fixes
```

## Documentation

- [AGENT-INSTRUCTIONS.md](AGENT-INSTRUCTIONS.md) — Step-by-step interactive setup and `--device-auth` login workflow for AI coding agents.
- [docs/HOW-IT-WORKS.md](docs/HOW-IT-WORKS.md) — Deep dive into `CODEX_ELECTRON_USER_DATA_PATH`, `CODEX_HOME`, file-backed auth, telemetry opt-out, badge icons, taskbar separation, and the `codex://` fallback router.
- [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md) — Every edge case encountered and fixed (UTF-8 BOM in `config.toml`, `CODEX_ELECTRON_USER_DATA_PATH`, unelevated sandbox banner, stale terminal `PATH`, isolated agent desktops, `--device-auth` workspace switching `HTTP 401`, MSIX toast click behavior).
