# QuickMemo

[English](README.md) | [日本語](README.ja.md)

[![CI](https://github.com/HR0101/QuickMemo/actions/workflows/ci.yml/badge.svg)](https://github.com/HR0101/QuickMemo/actions/workflows/ci.yml)
[![Platform](https://img.shields.io/badge/platform-macOS%2013%2B%20(Universal)-blue)](#requirements)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)

**A native macOS floating scratchpad built for AI CLI workflows (`!memo` / `!m`) — sticky per terminal tab and window.**

When running multiple AI CLI sessions (Claude Code, Codex CLI, Gemini CLI, etc.) across terminal tabs, QuickMemo gives each tab its own floating temporary memo window. Switch tabs and your memo switches automatically; switch to a browser and it hides out of your way; draft a prompt and send it straight back into your AI CLI with `⌘↩`.

---

## Why QuickMemo?

- **Non-blocking `!` launch**: Running `!memo` or `!m` inside Claude Code / Codex CLI / Gemini CLI spawns or signals the background app and returns your prompt immediately.
- **Per-Tab & Per-Window Isolation**:
  - Automatically follows active tabs in **Ghostty** and **Orca** (plus `Terminal.app`, `iTerm2`, and `WezTerm`).
  - Switching tabs hides the previous tab's memo and brings up the destination tab's memo without stealing keyboard focus.
  - Switching away to another regular app (browser, editor, etc.) hides the memo; returning to your terminal restores it at each tab's saved position and size.
- **Send Drafts Directly to Your AI CLI (`⌘↩` / `⇧⌘↩`)**:
  - Draft multi-line prompts beside your terminal, then press `⌘↩` to paste into the originating tab's input box (or `⇧⌘↩` to paste and submit). If text is selected, only the selection is sent.
- **Global Hotkey (`⌃⌥M`)**:
  - Jump between your terminal and the active tab's memo without typing `!memo` (configurable from the menu bar: `⌃⌥M`, `⌥Space`, `⌃Space`, `⌘⇧M`, or disabled).
- **Lightweight Yet Expressive**:
  - Up to 5 sub-pages per terminal tab (`⌘T`, `⌘⇧[`, `⌘⇧]`, `⌘⇧W`) with independent undo histories.
  - Per-tab color tags (`⌘1`–`⌘6`), window opacity (`⌘[` / `⌘]`), and mini-bar collapse (`⌘M`).
  - Plain-text Markdown highlighting, clickable `- [ ]` / `- [x]` checklists (`⌘L`), auto-list continuation on `Return`, and `Tab` / `⇧Tab` indentation.
  - Ephemeral by default (kept in RAM; discarded on Quit `⌘Q` / `!m -q`), with Markdown export (`⌘S`, `⌘⇧S`, `!m --export`).
- **Bilingual Native UI**: Automatically adapts to macOS **English** and **Japanese** system languages (`QUICK_MEMO_LANG=en|ja` overrides if desired).

---

## Supported Terminals

| Terminal | Tab / Window Auto-Tracking | Send to Terminal (`⌘↩` / `⇧⌘↩`) | Per-Tab Frame & Notes |
| --- | --- | --- | --- |
| **Ghostty** | Yes (AppleScript tab ID) | Yes (`input text` / `send key`) | Yes |
| **Orca** | Yes (`ORCA_PANE_KEY` + layout CLI) | Yes (`orca terminal send`) | Yes |
| **iTerm2** | Yes (AppleScript session ID) | Yes (`write text`) | Yes |
| **Terminal.app** | Yes (AppleScript TTY) | Clipboard fallback + focus | Yes |
| **WezTerm / others** | Env / TTY fallback (`WEZTERM_PANE`, `tty`) | Clipboard fallback + focus | Yes |

---

## Requirements

- **macOS 13.0+** (Universal Binary: Apple Silicon `arm64` + Intel `x86_64`)
- Building from source requires Xcode Command Line Tools (`xcode-select --install`)

---

## Installation

### Option 1: Build from Source (Recommended)

Zero external dependencies — builds natively with `swiftc` in seconds:

```bash
git clone https://github.com/HR0101/QuickMemo.git
cd QuickMemo
make install
```

This builds the Universal Binary `QuickMemo.app` and `quick-memo` CLI, and links `quick-memo`, `memo`, and `m` into `~/.local/bin` (pass `--no-short-alias` to `scripts/install.sh` if you prefer not to link `m`).

### Option 2: Download Release Archive

1. Download `QuickMemo-v0.3.0-macos-universal.zip` from [GitHub Releases](https://github.com/HR0101/QuickMemo/releases).
2. Unzip and run the included installer:

```bash
cd QuickMemo-v0.3.0-macos-universal
./install.sh
```

> **Note on Gatekeeper**: Because the release binary is ad-hoc signed without a paid Apple Developer ID certificate, macOS may quarantine downloaded archives. Either build from source (`make install`) or clear the quarantine attribute if prompted:
> ```bash
> xattr -cr ~/Applications/QuickMemo.app
> ```

Make sure `~/.local/bin` is in your `PATH` (in `~/.zshrc`):

```bash
export PATH="$HOME/.local/bin:$PATH"
```

---

## Usage

### Inside AI CLIs (Claude Code / Codex CLI / Gemini CLI) or Shell

```text
!memo                              # Open & focus memo for the current terminal tab
!m                                 # Shorthand alias
!memo check API error handling     # Append text and open current tab's memo
!m --page 2 prompt draft           # Append to sub-page 2 in the current tab
!m --color blue PR review notes    # Set color tag (none, blue, green, amber, red, purple)
!m -r fresh scratchpad             # Replace current page text
!m -l                              # List all tabs holding memos
!m --export                        # Export current tab's memo as Markdown
!m -c                              # Clear current tab's memo
!m -c -a                           # Clear all tabs' memos
!m -t                              # Toggle current tab's memo window
!m -H                              # Hide current tab's memo (keep in memory)
!m -p                              # Print current tab's memo to stdout
!m -y                              # Copy current tab's memo to clipboard
!m -q                              # Quit QuickMemo background app (discard all notes)
!git diff --stat | m -             # Append piped stdin to current tab's memo
```

### Keyboard Shortcuts

| Shortcut | Action |
| --- | --- |
| `⌃⌥M` (global) | Open/focus current tab's memo, or return focus to terminal |
| `⌘↩` | Paste selection (or full page) into originating terminal |
| `⇧⌘↩` | Paste selection (or full page) and press Enter in terminal |
| `⌘L` / click `[ ]` | Toggle checklist item (`- [ ]` ↔ `- [x]`) |
| `Tab` / `⇧Tab` | Indent / unindent lines |
| `⌘T` | Add sub-page (up to 5 per tab) |
| `⌘⇧[` / `⌘⇧]` | Switch to previous / next sub-page |
| `⌘⇧W` | Close current sub-page |
| `⌘1`–`⌘6` | Set color tag (Default, Blue, Green, Amber, Red, Purple) |
| `⌘M` | Collapse to mini-bar / expand |
| `⌘[` / `⌘]` | Decrease / increase window opacity |
| `⌘P` | Toggle always-on-top floating mode |
| `⌘S` / `⌘⇧S` | Save as Markdown… / Quick Export to folder |
| `⌘⇧C` / `⌘K` | Copy all / Clear current page (undoable with `⌘Z`) |
| `⌘F` / `⌘G` | Find / Find next |
| `⌘+` / `⌘-` / `⌘0` | Zoom font size in / out / reset |
| `Esc` / `⌘W` | Close current tab's memo (keep in memory) and focus terminal |
| `⌘Q` | Quit QuickMemo (discard all temporary memos) |

---

## Permissions & Troubleshooting

- **Ghostty Tab Tracking / Send Automation Prompt**:
  The first time QuickMemo queries Ghostty or sends text to it, macOS prompts: *"QuickMemo" wants access to control "Ghostty"*. Click **Allow**. If accidentally denied, enable it under **System Settings → Privacy & Security → Automation → QuickMemo**.
- **Accessibility / Input Monitoring**:
  Not required! Global hotkeys use Carbon `RegisterEventHotKey`, and tab tracking uses official Ghostty AppleScript / Orca CLI / `CGWindowListCopyWindowInfo`.

---

## Contributing & License

Contributions are welcome! See [CONTRIBUTING.md](CONTRIBUTING.md) and [CHANGELOG.md](CHANGELOG.md).  
Licensed under the [MIT License](LICENSE).
