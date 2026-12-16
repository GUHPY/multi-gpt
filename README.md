<p align="center">
  <img src="assets/banner.svg" alt="Multi Desktop Clients for GPT and Claude" width="100%" />
</p>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-22c55e.svg?style=flat-square" alt="MIT License" /></a>
  <img src="https://img.shields.io/badge/Platform-Windows%2010%20%2F%2011-0078D4?style=flat-square&logo=windows&logoColor=white" alt="Windows 10/11" />
  <img src="https://img.shields.io/badge/ChatGPT%20Desktop-Multi--GPT-10A37F?style=flat-square" alt="ChatGPT Desktop" />
  <img src="https://img.shields.io/badge/Claude%20Desktop-Multi--Claude-D97757?style=flat-square" alt="Claude Desktop" />
  <img src="https://img.shields.io/badge/Telemetry-Opt--Out-0f172a?style=flat-square" alt="Telemetry Opt-Out" />
  <img src="https://img.shields.io/badge/Setup-AI%20Agent%20Ready-7c3aed?style=flat-square" alt="AI Agent Ready" />
</p>

# Multi Desktop Clients for GPT and Claude

Built for people who genuinely **love the native desktop app experience** — and want to run multiple **ChatGPT Desktop (`OpenAI.Codex`)** and **Claude Desktop** accounts side by side on Windows without signing in and out, without patching official binaries, and without sharing sessions or telemetry between profiles.

Instead of pushing you into web tabs or third-party wrappers, this repository gives you isolated native desktop instances with color-coded taskbar icons, simultaneous authenticated CLIs (`codex-<id>` and `multi-claude code <id>`), maximum telemetry opt-out, optional secondary-drive storage, and native **OAuth fallback link routers** (`Multi-GPT Router` for `codex://` and `Multi-Claude Router` for `claude://`) for users who prefer signing in with OAuth.

---

## Highlights

- **Native Desktop First:** Keeps your default ChatGPT Desktop and Claude Desktop apps untouched while spinning up dedicated, color-coded native desktop profiles with separate Windows taskbar buttons (`AppUserModelID`).
- **True Per-Account Isolation:**
  - **ChatGPT Desktop (`multi-gpt`):** Isolates `CODEX_ELECTRON_USER_DATA_PATH`, `--user-data-dir`, and `CODEX_HOME` (with file-backed credentials, UTF-8 without BOM `config.toml`, and `[windows] sandbox = "unelevated"`).
  - **Claude Desktop (`multi-claude` + privacy kit):** Built on [`thomasog/multi-claude`](https://github.com/thomasog/multi-claude) with isolated `--user-data-dir` and `CLAUDE_CONFIG_DIR`, plus our privacy/isolation layer (`scripts/configure-claude-privacy.ps1`) supporting secondary drives and optional NTFS junctions to existing `.claude` folders.
- **Maximum Telemetry Opt-Out:**
  - **ChatGPT / Codex:** Disables analytics, feedback, OpenTelemetry exporters, prompt logging, crash reporting, and pings (`config.toml` + environment variables + Chromium flags).
  - **Claude Desktop / Claude Code:** Goes even further with Claude's full opt-out matrix (`CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC`, `DISABLE_TELEMETRY`, `DISABLE_ERROR_REPORTING`, `DISABLE_BUG_COMMAND`, `CLAUDE_CODE_DISABLE_FEEDBACK_SURVEY`, `CLAUDE_CODE_SEND_FEEDBACK`, `OTEL_SDK_DISABLED`, `DO_NOT_TRACK`).
- **Simultaneous Authenticated Terminals:** Run `codex-<id>` and `multi-claude code <id>` across multiple accounts concurrently in separate terminals without credential collisions.
- **OAuth Fallback Link Routers Included:** Native dark WinForms pickers (`Multi-GPT Router` for `codex://` and `Multi-Claude Router` for `claude://`) intercept OAuth sign-in callbacks and deep links and route them straight to the exact isolated profile — plus one-command reset scripts if a Windows MSIX auto-update resets your default protocol handler.
- **Zero-Dependency Windows Implementation:** Pure Windows PowerShell 5.1 + tiny inline C# Win32 interop (`MultiGpt.cs`). Official MSIX apps update normally.

---

## AI-Assisted Onboarding (Recommended)

This repository is designed to be set up interactively by any AI coding agent (**Antigravity**, **Claude Code**, **Codex**, **Cursor**, etc.).

Point your agent at **[`AGENT-INSTRUCTIONS.md`](AGENT-INSTRUCTIONS.md)** (or [`AGENTS.md`](AGENTS.md)) with a prompt like:

> *"Clone `https://github.com/GUHPY/multigptclaude` and follow `AGENT-INSTRUCTIONS.md` to configure my desktop accounts."*

The agent will:
1. **Scan all local drives first (read-only)** via `scripts/discover-accounts.ps1` to detect any already-authenticated ChatGPT/Codex and Claude accounts with valid tokens — letting you identify your primary accounts, **relocate/reuse** existing accounts without re-authenticating, or add brand-new ones.
2. Ask whether you want to configure **Multi-Claude**, **Multi-GPT**, or **both** (and surface upfront notes about Claude's OAuth fallback helper and Codex `--device-auth` single-workspace tokens).
3. Walk through each extra instance one by one (`Instance 2`, `Instance 3`, ...) asking for:
   - **App display name** (e.g. `ChatGPT (work@example.com)` / `Claude (work@example.com)`)
   - **Icon color** (hex or color name)
   - **Install drive** (e.g. `C:`, `D:`, `E:`)
4. Create a dedicated **Start Menu shortcut** with its colored icon and taskbar `AppUserModelID`, apply full isolation and maximum telemetry opt-out, and repeat until you say **done / stop / finish**.
5. For fresh **ChatGPT / Codex** accounts, run `codex-<id> login --device-auth` in the background and send the clickable URL + one-time code directly in chat.
6. Register and verify the **OAuth fallback routers** (`Multi-GPT Router` and/or `Multi-Claude Router`) — and give you the exact reset command whenever Windows needs to re-bind `codex://` or `claude://`.

---

## Manual Quick Start

### Requirements
- Windows 10 or Windows 11
- Official **ChatGPT Desktop (`OpenAI.Codex`)** for Multi-GPT and/or official **Claude Desktop (`Claude`)** for Multi-Claude
- Optional: `codex` CLI and/or `claude` CLI on `PATH`

### 1. Clone the repository

```powershell
git clone https://github.com/GUHPY/multigptclaude.git
cd multigptclaude
```

### 2. Multi-GPT (ChatGPT Desktop + Codex CLI)

```powershell
# Install multi-gpt into %USERPROFILE%\.multi-gpt and add to PATH
powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1

# Discover already-authenticated ChatGPT/Codex and Claude accounts across all local drives (read-only)
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\discover-accounts.ps1

# Create isolated profiles (optional: --color, --display-name, --drive, --data-root, --link-codex-home)
multi-gpt add work     --color 140f99 --display-name "ChatGPT (work)"     --drive C
multi-gpt add personal --color 990f84 --display-name "ChatGPT (personal)" --drive D --link-codex-home "D:\existing\.codex"

# Authenticate each account via device-code auth (avoids port 1455 & browser cookie collisions)
codex-work login --device-auth
codex-personal login --device-auth

# Open simultaneous Codex terminals on different accounts
codex-work
codex-personal

# Optional: repair OpenAI.Codex bundled plugins (in-app browser & app tools) if WindowsApps EFS copy failed
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\repair-codex-bundled-plugins.ps1

# Optional: register (or reset) the codex:// OAuth fallback router
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\register-codex-router.ps1
```

Other `multi-gpt` commands: `multi-gpt list`, `multi-gpt open <id>`, `multi-gpt codex <id> [args]`, `multi-gpt doctor`, `multi-gpt rename <id> --display-name "<name>"`, `multi-gpt remove <id> [--purge]`.

### 3. Multi-Claude (Claude Desktop + Claude Code + Privacy Kit)

Built on top of [`thomasog/multi-claude`](https://github.com/thomasog/multi-claude) with our privacy, drive placement, junction linking, and OAuth router additions (full walkthrough in [`docs/MULTI-CLAUDE.md`](docs/MULTI-CLAUDE.md)):

```powershell
# 1. Install multi-claude (once)
irm https://raw.githubusercontent.com/thomasog/multi-claude/main/install.ps1 | iex

# 2. Create an isolated Claude Desktop + Claude Code profile
multi-claude add work --color 609c00 --claude-code own

# 3. Apply maximum telemetry opt-out, optional secondary drive, optional existing .claude link & router metadata
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\configure-claude-privacy.ps1 `
  -Profile work -Color 609c00 -DisplayName "Claude (work)" -Drive C

# 4. Run Claude Code simultaneously on that profile
multi-claude code work

# 5. Register (or reset) the claude:// OAuth fallback router
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\register-claude-router.ps1
```

---

## OAuth Fallback Routers (Reset Command)

Windows MSIX app updates can reset the default handler for `codex://` or `claude://` back to the primary app. If clicking an OAuth browser callback stops opening the profile picker, run the matching reset command:

```powershell
# Reset Multi-Claude Router (claude://)
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\register-claude-router.ps1

# Reset Multi-GPT Router (codex://)
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\register-codex-router.ps1
```

Then confirm the default once in Windows 11:
`Win + R` → `ms-settings:defaultapps` → **Choose defaults by link type** → search `CLAUDE` or `CODEX` → select **Multi-Claude Router** / **Multi-GPT Router** → **Set default**.

---

## Repository Structure

```text
multigptclaude/
├── README.md                              # Overview, badges, quick start
├── LICENSE                                # MIT License
├── AGENTS.md                              # Concise AI agent entrypoint
├── AGENT-INSTRUCTIONS.md                  # Full interactive onboarding & OAuth router guide for AI agents
├── install.ps1                            # Installs multi-gpt into %USERPROFILE%\.multi-gpt
├── assets/
│   └── banner.svg                         # Repository header banner
├── src/windows/
│   ├── multi-gpt.ps1                      # Multi-GPT CLI, profile launcher, badge renderer & shims
│   ├── codex-url-router.ps1               # Dynamic dark WinForms router for codex:// links
│   ├── claude-url-router.ps1              # Dynamic dark WinForms router for claude:// links
│   ├── MultiGpt.cs                        # Win32 interop (AppUserModelID, ITaskbarList, badge .ico, PATH)
│   └── Import-Interop.ps1                 # C# interop loader
├── scripts/
│   ├── discover-accounts.ps1              # Read-only scanner for authenticated GPT & Claude accounts across all drives
│   ├── repair-codex-bundled-plugins.ps1   # Repairs OpenAI.Codex bundled plugins (browser/app-tools) & AGENTS.md rule
│   ├── register-codex-router.ps1          # Registers / resets Multi-GPT Router (codex://)
│   ├── register-claude-router.ps1         # Registers / resets Multi-Claude Router (claude://)
│   └── configure-claude-privacy.ps1       # Max telemetry opt-out, drive junction & metadata for multi-claude
└── docs/
    ├── HOW-IT-WORKS.md                    # Technical architecture (ChatGPT Desktop, Codex CLI, routers)
    ├── MULTI-CLAUDE.md                    # Complete Multi-Claude privacy, isolation & OAuth router guide
    └── TROUBLESHOOTING.md                 # Verified fixes & Windows MSIX caveats for both apps
```

---

## Documentation

- [`AGENT-INSTRUCTIONS.md`](AGENT-INSTRUCTIONS.md) — Complete interactive workflow for AI coding agents (Multi-Claude & Multi-GPT onboarding + OAuth fallback router recovery)
- [`docs/MULTI-CLAUDE.md`](docs/MULTI-CLAUDE.md) — Multi-Claude isolation, maximum telemetry opt-out, secondary drives, existing `.claude` junctions, and `claude://` router guide
- [`docs/HOW-IT-WORKS.md`](docs/HOW-IT-WORKS.md) — Deep dive into `CODEX_ELECTRON_USER_DATA_PATH`, UTF-8 no-BOM `config.toml`, taskbar grouping, and dynamic protocol routers
- [`docs/TROUBLESHOOTING.md`](docs/TROUBLESHOOTING.md) — Known Windows MSIX caveats and verified fixes for both ChatGPT Desktop and Claude Desktop

---

## Credits & License

- Multi-Claude desktop isolation builds upon [`thomasog/multi-claude`](https://github.com/thomasog/multi-claude).
- Released under the [MIT License](LICENSE).
