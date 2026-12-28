<div align="center">

# QuickMemo

**A native macOS floating scratchpad built for AI CLI workflows (`!memo` / `!m`) — sticky per terminal tab and window.**

[English](README.md) · [日本語](README.ja.md)

[![CI](https://github.com/HR0101/QuickMemo/actions/workflows/ci.yml/badge.svg)](https://github.com/HR0101/QuickMemo/actions/workflows/ci.yml)
[![Platform](https://img.shields.io/badge/platform-macOS%2013%2B%20(Universal)-0A84FF?style=flat)](https://github.com/HR0101/QuickMemo/releases)
[![Swift 6](https://img.shields.io/badge/Swift-6%20%C2%B7%20Zero%20Deps-F05138?style=flat)](#installation)
[![License: GPL v3](https://img.shields.io/badge/License-GPLv3-34C759?style=flat)](LICENSE)

[Demo](#see-it-in-action) · [Auto-Tracking](#per-tab--window-auto-tracking) · [Send to Terminal](#draft--send-straight-to-your-ai-cli) · [Features](#lightweight-yet-expressive) · [Install](#installation) · [CLI & Shortcuts](#cli-reference--shortcuts)

<br />

<img src="docs/images/hero-workspace.png" alt="QuickMemo floating beside Ghostty running Claude Code on macOS" width="92%" />

<sub><em>Type <code>!m --color blue</code> inside Claude Code, Codex CLI, or Gemini CLI — your terminal prompt returns immediately while a per-tab floating scratchpad opens alongside it.</em></sub>

</div>

---

## Why QuickMemo?

When running multiple AI CLI sessions (**Claude Code**, **Codex CLI**, **Gemini CLI**) across terminal tabs or worktrees, keeping track of refactoring checklists, intermediate snippets, and multi-line prompt drafts gets messy fast.

QuickMemo gives **each terminal tab its own temporary floating window** that stays out of your way:

- **Non-blocking `!` launch**: Running `!memo` or `!m` signals the background app over a local Unix socket and returns your AI CLI prompt immediately.
- **Per-tab isolation**: Switching tabs hides the previous tab's memo and restores the target tab's memo at its saved position and size—without stealing keyboard focus.
- **Zero-clutter auto-hide**: Switching to a browser, IDE, or any non-terminal app hides your memos automatically; returning to the terminal brings them right back.
- **Direct prompt delivery**: Draft multi-line prompts beside your terminal and press `⌘↩` to paste straight into the originating tab (or `⇧⌘↩` to paste & submit).
- **Zero Accessibility permissions**: Powered by Carbon `RegisterEventHotKey` (`⌃⌥M`), Ghostty AppleScript, Orca CLI, and `CGWindowListCopyWindowInfo`.

---

## See It in Action

<div align="center">
  <img src="docs/images/demo-workflow.gif" alt="QuickMemo workflow animation: !m launch, clickable checklist, tab switch auto-tracking, Cmd+Return paste, and mini-bar collapse" width="88%" />
</div>

1. Launch with `!m --color blue` directly inside any AI CLI without blocking the session.
2. Check off tasks by clicking `[ ]` ↔ `[x]` or pressing `⌘L`.
3. Switch terminal tabs — each tab restores its own memo, color tag, and window geometry automatically.
4. Draft a prompt and press `⌘↩` (`⇧⌘↩` to submit) to send it straight back into your AI CLI input box.
5. Collapse with `⌘M` to a sleek 36px mini-bar whenever you want maximum terminal space.

---

## Per-Tab & Window Auto-Tracking

<div align="center">
  <img src="docs/images/per-tab-tracking.png" alt="Per-tab and per-app auto-tracking across Ghostty, Orca, and Chrome" width="96%" />
</div>

### Supported Terminals

| Terminal | How the tab is identified | Follows tab switches | Send to Terminal (`⌘↩` / `⇧⌘↩`) | Permission | Tested on a real app |
| --- | --- | --- | --- | --- | --- |
| **Ghostty** | Tab ID looked up by TTY (front tab on versions that do not expose the TTY) | Yes | Direct, to the originating tab | Automation | 1.4.0: lookup and sending |
| **WezTerm** | Pane ID (`WEZTERM_PANE`) | Yes (`wezterm cli`) | Direct, to the originating pane | None | 20240203: tracking and sending |
| **Orca** | Tab ID (`ORCA_PANE_KEY`) | Yes (`orca` CLI) | Direct, to the originating terminal | None | 1.4.261: tracking and sending |
| **iTerm2** | Session ID | Yes | Direct, to the originating session | Automation | 3.7.11: tracking and sending |
| **Terminal.app** | TTY | Yes | Copies to clipboard and focuses the app | Automation | macOS 26: window following and copying |
| **Warp** | Tabs cannot be identified; one memo is shared by the whole app | Per app | Copies to clipboard and focuses the app | None | Not yet |
| **Others** | TTY | No (hidden when you switch apps; run `!m` to show it again) | Copies to clipboard | None | Not yet |

**If the memo's tab is not available, nothing is sent to another tab.** When that tab was closed, the terminal does not respond, or permission is missing, the text is copied to the clipboard and "Copied" is shown instead.

- **Splits**: Ghostty and Orca share one memo per tab, and Ghostty sends to the focused pane of that tab. iTerm2 and WezTerm keep a separate memo per pane.
- **Terminal.app and other TTY-based terminals**: macOS can reuse a TTY after its tab closes, so a new tab may show the memo of a closed one. Clear memos you no longer need with `!m -c`.
- **AI CLIs**: `!m` was tested on Codex CLI 0.180.0 and Antigravity CLI 1.6.4 in addition to Claude Code. Gemini CLI has not been tested.
- **tmux and older Ghostty versions**: The originating tab cannot be determined from inside tmux, or in Ghostty versions that do not expose the TTY. The memo then belongs to whichever tab is in front when `!m` runs, and is sent to that tab.

---

## Draft & Send Straight to Your AI CLI

<div align="center">
  <img src="docs/images/send-to-terminal.png" alt="Selecting a drafted prompt in QuickMemo and pasting directly into Ghostty Claude Code with Cmd+Return" width="96%" />
</div>

- **Selection-aware**: Highlight specific lines to send only the selection, or leave unselected to send the entire page. While text is selected, the memo's header shows how much is selected, and you can also send it from the right-click menu.
- **Multi-line safe**: Multi-line prompts are pasted as one block through Ghostty's `input text`, WezTerm's `wezterm cli send-text`, `orca terminal send`, or iTerm2's `write text` with bracketed paste. In Orca and iTerm2, a shell without bracketed paste support, such as the bash 3.2 bundled with macOS, still runs each line as it arrives, with stray characters such as `00~` added.
- **Two send modes**:
  - `⌘↩` — Paste draft into the originating terminal's input box (ideal for reviewing or adding `@file` context before running).
  - `⇧⌘↩` — Paste and press Enter immediately. If you have remapped Enter to insert a newline in your AI CLI, the text is not submitted; press your own submit key.

---

## Lightweight Yet Expressive

<div align="center">
  <img src="docs/images/features-showcase.png" alt="QuickMemo features: 6 color tags, up to 5 sub-pages, Markdown highlighting, clickable checklists, mini-bar collapse, and window opacity" width="96%" />
</div>

- **6 Per-Tab Color Tags (`⌘1`–`⌘6` / `--color`)**: Visually separate tabs with Default, Blue, Green, Amber, Red, or Purple top accent strips.
- **Up to 5 Sub-Pages per Tab (`⌘T`, `⌘⇧[`, `⌘⇧]`, `⌘⇧W`)**: Keep investigation notes on Page 1 and prompt drafts on Page 2—each with its own independent Undo stack.
- **Plain-Text Markdown & Clickable Checklists**: Highlights `# Headings`, `**bold**`, `` `inline code` ``, `> quotes`, and ` ```fenced blocks``` `. Click `- [ ]` / `- [x]` directly or press `⌘L`, auto-continue lists on `Return`, and indent with `Tab` / `⇧Tab` without interfering with Japanese/CJK IME composition.
- **Edit Mode & View Mode (`⌘E`)**: View mode hides markers such as `#` and `**` and shows headings, lists, quotes, code, tables, and links as formatted text. Each memo remembers its mode, and new memos open in edit mode.
  - Text cannot be edited in view mode, but checkboxes can still be clicked (`⌘Z` undoes it).
  - `⌘↩` and Copy All use the original Markdown. If you select text, it is sent or copied as displayed, without markers.
  - Only `http`, `https`, and `mailto` links can be opened. Images are not loaded; their description is shown as a link.
- **Mini-Bar Collapse (`⌘M`) & Opacity (`⌘[` / `⌘]`)**: Shrink down to a 36px floating bar or dial opacity between `45%` and `100%` to read terminal output underneath.
- **Ephemeral by Default + Markdown Export**: Notes stay in RAM and vanish on Quit (`⌘Q` / `!m -q`), or export anytime with `⌘S`, `⌘⇧S`, or `!m --export` (files are readable only by you, `0600`). If you want them back after a restart, turn on [saving](#saving-restoring-and-searching-memos).
- **Prompt Templates**: Save prompts you reuse and insert them with `!m --template <name>` or from the menu bar.

---

## Saving, Restoring, and Searching Memos

Saving is **off by default**. To turn it on, choose 1, 7, or 30 days under **Save Memos** in the menu bar.

- **After QuickMemo restarts**: Memos return to their tabs as long as the terminal app kept running. They start hidden, so run `!m` in a tab to show its memo.
- **After the terminal quits**: This applies even when saving is off, as long as QuickMemo keeps running. Tab IDs can be reused by unrelated tabs, so memos are kept separately instead of being attached to a guessed tab. Pick one from **Tab Memos** in the menu bar, or run `!m --restore`, to move it into the current tab.
- **Searching**: `!m --find` covers titles and text. Memos that are not saved are never searched.
- **Deleting**: Clearing a memo also removes it from the saved file. Choosing **Do Not Save** deletes the saved file. Expired memos are removed the next time QuickMemo runs.

> **Memos are saved without encryption** in `~/Library/Application Support/QuickMemo/memos.json`, readable only by your macOS account and excluded from Time Machine. For memos containing API keys or other secrets, use `!m --no-save` or **Don't Save This Tab's Memo**. This lasts until QuickMemo quits, so set it again after a restart.

Templates are Markdown files in `~/Library/Application Support/QuickMemo/Templates`, and are stored regardless of the saving setting. Edit or delete them in any editor.

---

## Moving Finished Memos to Obsidian or a Folder

Choose a folder under **Append to Notes** in the menu bar (off until you do). Finished memos are then appended as Markdown and cleared, all pages together:

- **When you say so**: the check mark in the memo, `⇧⌘D`, or `!m --done`.
- **When the tab closes** (optional, **Append and Clear When a Tab Closes**): works in Ghostty 1.4, WezTerm, iTerm2, and Terminal.app while QuickMemo is running. Memos are appended about 5 to 15 seconds after the tab closes. Checked by closing tabs in Ghostty 1.4.0, iTerm2 3.7.11, Terminal.app, and WezTerm. Orca and Warp are not supported, because QuickMemo cannot tell that a tab was closed.

| Folder | Where memos go |
| --- | --- |
| Obsidian vault | Today's daily note, using the folder, date format, and template set in Obsidian |
| Any other folder | One file per day, such as `2026-12-27.md` |

- **A memo is cleared only after it has been written.** If the note cannot be written, the memo stays and the reason is shown.
- You can keep the note open in Obsidian. Text you were typing and the appended memo were both kept (tested with Obsidian 1.12.7).
- Memos marked **Don't Save This Tab's Memo** (`--no-save`) are never appended automatically. Quitting the terminal does not append anything either.
- Daily note formats with month or weekday names, and templates using Templater or other plugins, are not supported. For such templates, open today's note in Obsidian first; QuickMemo then appends to it.

> **Notes are not encrypted**, and a synced vault uploads them. Do not append memos containing API keys or other secrets.

---

## Hiding Memos While Screen Sharing

- **Privacy Mode** (the crossed-out eye in the memo, `⇧⌘H`, or the menu bar): hides every memo with one click and keeps them hidden, even when you switch tabs, run `!m`, or restart QuickMemo. Text added with `!m` is still stored. While it is on, the menu bar icon becomes a crossed-out eye; choose **Privacy Mode** there to turn it off.
- **Exclude Memos from Screen Sharing and Recording** (menu bar, off by default): memos stay on your own screen but do not appear in captures. Checked on macOS 26.7 with live ScreenCaptureKit capture; other versions and meeting apps have not been tested.

> The exclusion setting covers only the memo window. Menus and dialogs, including the tab names in **Tab Memos**, can still be captured. Use Privacy Mode when a memo must not be seen, and check with a test recording before you rely on the exclusion.

---

## Native macOS Light & Dark · English & Japanese

<div align="center">
  <img src="docs/images/bilingual-light-dark.png" alt="QuickMemo Light Mode in Japanese and Dark Mode in English with native macOS menu bar dropdown" width="96%" />
</div>

QuickMemo runs as a lightweight `LSUIElement` menu bar accessory (`note.text`) with frosted AppKit vibrancy (`NSVisualEffectView`), automatically matching macOS Light/Dark appearance and English/Japanese system languages (override anytime via `QUICK_MEMO_LANG=en|ja`).

---

## Installation

### Requirements

- **macOS 13.0+** (Universal Binary: Apple Silicon `arm64` + Intel `x86_64`)
- Building from source requires Xcode Command Line Tools (`xcode-select --install`)

### Option 1: Homebrew (Recommended)

```bash
brew install --cask HR0101/tap/quickmemo   # install
brew upgrade --cask quickmemo              # upgrade
brew uninstall --cask quickmemo            # uninstall (add --zap to remove preferences too)
```

This also installs the `quick-memo`, `memo`, and `m` commands. Before you use it:

- **You must allow it after installing and after every upgrade**: QuickMemo is not signed with a paid Apple Developer ID, so macOS blocks it by default. Once you have checked that you trust the release, run the `xattr` command that Homebrew prints. macOS may also ask for Automation permission again after an upgrade.
- **Upgrading or uninstalling discards your memos unless saving is on**: Both quit QuickMemo. Run `!m --export` first for anything you need. Exported files are never removed, but `--zap` also deletes saved memos and templates.
- **If you previously used `install.sh` or `make install`**: The `quick-memo`, `memo`, and `m` links in `~/.local/bin` may take precedence, so remove them first.

### Option 2: Build from Source

Zero external dependencies — compiles natively with `swiftc` in seconds:

```bash
git clone https://github.com/HR0101/QuickMemo.git
cd QuickMemo
make install
```

This builds the Universal Binary `QuickMemo.app` and `quick-memo` CLI, and links `quick-memo`, `memo`, and `m` into `~/.local/bin` (pass `--no-short-alias` to `scripts/install.sh` if you prefer not to link `m`).

### Option 3: Download Release Archive

1. Download `QuickMemo-v0.7.0-macos-universal.zip` from [GitHub Releases](https://github.com/HR0101/QuickMemo/releases).
2. Unzip and run the included installer:

```bash
cd QuickMemo-v0.7.0-macos-universal
./install.sh
```

> **Note on Gatekeeper**: Because the release binary is ad-hoc signed without a paid Apple Developer ID certificate, macOS may quarantine downloaded archives. Either build from source (`make install`) or clear the quarantine attribute if prompted:
> ```bash
> xattr -dr com.apple.quarantine ~/Applications/QuickMemo.app ~/.local/bin/quick-memo
> ```

Ensure `~/.local/bin` is in your `PATH` (in `~/.zshrc`):

```bash
export PATH="$HOME/.local/bin:$PATH"
```

---

## CLI Reference & Shortcuts

### Inside AI CLIs (Claude Code / Codex CLI / Gemini CLI) or Shell

```bash
!memo                              # Open & focus memo for the current terminal tab
!m                                 # Shorthand alias
!memo check API error handling     # Append text and open current tab's memo
!m --page 2 prompt draft           # Append to sub-page 2 in the current tab
!m --color blue PR review notes    # Set color tag (none, blue, green, amber, red, purple)
!m -r fresh scratchpad             # Replace current page text
!m -l                              # List all tabs holding memos
!m --export                        # Export current tab's memo as Markdown
!m --done                          # Append current tab's memo to your notes, then clear it
!m -c                              # Clear current tab's memo
!m -c -a                           # Clear all tabs' memos
!m -t                              # Toggle current tab's memo window
!m -H                              # Hide current tab's memo (keep in memory)
!m -p                              # Print current tab's memo to stdout
!m -y                              # Copy current tab's memo to clipboard
!m -q                              # Quit QuickMemo (discards all notes unless saving is on)
!m --template review               # Insert the "review" prompt template
!m --save-template review          # Save the current page as a template (-r to overwrite)
!m --find "api error" --since 7d   # Search saved memos (saving must be on)
!m --restore                       # Move the latest restored memo into the current tab
!git diff --stat | m -             # Append piped stdin to current tab's memo
```

<details>
<summary><strong>All CLI Flags & Options</strong></summary>

| Option | Description |
| --- | --- |
| `-r, --replace` | Replace current page instead of appending text |
| `--page <1..5>` | Target sub-page (`1..5`) in the current terminal tab |
| `--color <name>` | Set color tag (`none`, `blue`, `green`, `amber`, `red`, `purple`) |
| `--export [path]` | Export current tab's memo to a Markdown file |
| `--done` | Append the whole memo to the [note folder](#moving-finished-memos-to-obsidian-or-a-folder), then clear it |
| `-c, --clear` | Clear current tab's memo (combine with `-a/--all` or `-o/--open`) |
| `-t, --toggle` | Toggle current tab's memo window visibility |
| `-H, --hide` | Hide current tab's memo window (keep contents in RAM) |
| `-p, --print` | Print current tab's memo to stdout |
| `-y, --copy` | Copy current tab's memo to clipboard |
| `-l, --list` | List all tabs holding active memos |
| `--pin` / `--unpin` | Toggle always-on-top floating state for the current tab |
| `--no-focus` | Open or update memo without stealing focus from terminal |
| `-, --stdin` | Read text from stdin and append to current tab's memo |
| `-q, --quit` | Quit QuickMemo background app (discards all memos unless saving is on) |
| `-f, --find <text>` | Search saved memos by title and text, newest first |
| `--since <when>` | Only memos updated since, e.g. `7d`, `12h`, or `2026-12-27` (works with or without `--find`) |
| `--restore [id]` | Move a restored memo into the current tab (the most recent one if `id` is omitted) |
| `--no-save` / `--allow-save` | Keep the current tab's memo off the disk until QuickMemo quits / allow saving again |
| `--template <name>` | Insert a prompt template into the current page |
| `--templates` | List prompt templates |
| `--save-template <name>` | Save the current page as a template (`-r` to overwrite) |
| `--delete-template <name>` | Delete a template |

</details>

### Keyboard Shortcuts

| Category | Shortcut | Action |
| --- | --- | --- |
| **Focus & Send** | `⌃⌥M` (global) | Open/focus current tab's memo, or return focus to terminal *(configurable in menu bar)* |
| | `⌘↩` | Paste selection (or full page) into originating terminal |
| | `⇧⌘↩` | Paste selection (or full page) and press Enter in terminal |
| | `Esc` / `⌘W` | Close current tab's memo (keep in memory) and focus terminal |
| **Editing** | `⌘L` / click `[ ]` | Toggle checklist item (`- [ ]` ↔ `- [x]`) |
| | `⌘E` | Switch between edit mode and view mode |
| | `Tab` / `⇧Tab` | Indent / unindent lines |
| | `⌘F` / `⌘G` | Find / Find next |
| | `⌘⇧C` / `⌘K` | Copy all / Clear current page (undoable with `⌘Z`) |
| **Sub-Pages & Tags** | `⌘T` / `⌘⇧W` | Add sub-page (up to 5 per tab) / Close current sub-page |
| | `⌘⇧[` / `⌘⇧]` | Switch to previous / next sub-page |
| | `⌘1`–`⌘6` | Set color tag (Default, Blue, Green, Amber, Red, Purple) |
| **Window & Export** | `⌘M` | Collapse to mini-bar / expand |
| | `⌘[` / `⌘]` | Decrease / increase window opacity (`45%`–`100%`) |
| | `⌘P` | Toggle always-on-top floating mode |
| | `⇧⌘H` | Turn on Privacy Mode (turn it off from the menu bar) |
| | `⌘+` / `⌘-` / `⌘0` | Zoom font size in / out / reset |
| | `⌘S` / `⌘⇧S` | Save as Markdown… / Quick Export to folder |
| | `⇧⌘D` | Append to notes and clear |
| | `⌘Q` | Quit QuickMemo (discards all memos unless saving is on) |

---

## Permissions & Troubleshooting

- **Automation Prompt for Ghostty, iTerm2, and Terminal.app**:
  For example, the first time QuickMemo queries Ghostty or sends text to it, macOS prompts: *"QuickMemo" wants access to control "Ghostty"*. Click **Allow**. If accidentally denied, enable it under **System Settings → Privacy & Security → Automation → QuickMemo**.
- **Accessibility / Input Monitoring**:
  **Not required.** Global hotkeys use Carbon `RegisterEventHotKey` (`⌃⌥M`, `⌥Space`, `⌃Space`, `⌘⇧M`, or Disabled), IPC runs over a local `0600` Unix domain socket (`/tmp/quick-memo-$UID/ipc.sock`), and tab detection uses official Ghostty AppleScript / Orca CLI / `CGWindowListCopyWindowInfo`.

---

## Contributing & License

Contributions are welcome! See [CONTRIBUTING.md](CONTRIBUTING.md) and [CHANGELOG.md](CHANGELOG.md).  
Copyright (C) 2026 HR0101. Licensed under the [GNU General Public License v3.0](LICENSE) (`GPL-3.0-only`). Versions up to 0.6.0 were released under the MIT License.
