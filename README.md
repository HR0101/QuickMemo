<div align="center">

# QuickMemo

**A sticky note for every terminal tab.**

A macOS notepad that floats next to Claude Code, Codex CLI, and Antigravity CLI.

[English](README.md) · [日本語](README.ja.md)

[![CI](https://github.com/HR0101/QuickMemo/actions/workflows/ci.yml/badge.svg)](https://github.com/HR0101/QuickMemo/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/HR0101/QuickMemo?color=0A84FF)](https://github.com/HR0101/QuickMemo/releases)
[![macOS 13+](https://img.shields.io/badge/macOS-13%2B-0A84FF)](#install)
[![License: GPL v3](https://img.shields.io/badge/License-GPLv3-0A84FF)](LICENSE)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/demo-en-dark.gif" />
  <img src="docs/images/demo-en-light.gif" alt="Open a memo with !m, check off an item, and switch tabs to see the memo change with them. The selected text is sent to the terminal with Command-Return" width="100%" />
</picture>

<sub>The memos are real captures. The terminal is a simplified illustration.</sub>

</div>

## Install

```bash
brew install --cask HR0101/tap/quickmemo
```

QuickMemo is not signed with a paid Apple Developer ID, so macOS blocks it by default. Once you have checked that you trust this project, run **the `xattr` command that Homebrew prints after installing**. You need to do this again after each upgrade.

Then type `!m` in your AI CLI to open that tab's memo. In a regular shell, type `m`.

<details>
<summary><strong>Upgrading, uninstalling, and other ways to install</strong></summary>

Requires macOS 13 or later, on Apple silicon or Intel.

**Upgrade and uninstall**

```bash
brew upgrade --cask quickmemo
brew uninstall --cask quickmemo   # add --zap to remove settings, saved memos, and templates
```

Both quit QuickMemo, which discards your memos unless [saving](docs/saving.md) is on. Export anything you need first with `!m --export`. macOS may also ask for Automation permission again.

**Build from source** (requires Xcode Command Line Tools)

```bash
git clone https://github.com/HR0101/QuickMemo.git
cd QuickMemo
make install
```

This links `quick-memo`, `memo`, and `m` into `~/.local/bin`. If you don't want `m`, run `./scripts/install.sh --no-short-alias` instead.

**From a release archive**

```bash
curl -fLO https://github.com/HR0101/QuickMemo/releases/latest/download/install.sh
bash install.sh --release latest
```

This downloads the zip from [Releases](https://github.com/HR0101/QuickMemo/releases), checks its SHA-256 to make sure it is intact, and installs into `~/Applications` and `~/.local/bin`. Run it again to update. If you unzip an archive yourself, run `./install.sh` inside it. If macOS blocks the app, allow it with:

```bash
xattr -dr com.apple.quarantine ~/Applications/QuickMemo.app ~/.local/bin/quick-memo
```

With `make install` and `install.sh`, `~/.local/bin` must be in your `PATH`. To remove QuickMemo or switch to Homebrew, quit it and run `uninstall.sh` (`./scripts/uninstall.sh` in the source folder). Saved memos and settings are kept unless you add `--delete-data`, which also deletes the encryption key.

Homebrew also installs shell completions. With the other methods, [set them up yourself](docs/usage.md#completing-commands).

</details>

## What it does

### Switch tabs, and the memo switches too

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/tabs-en-dark.png" />
  <img src="docs/images/tabs-en-light.png" alt="The api tab shows a blue memo and the docs tab shows a green one" width="100%" />
</picture>

This is one window before and after switching tabs. Every tab has its own memo and remembers its text, position, and color. Memos hide when you move to another app and come back when you return to the terminal, without taking keyboard focus.

### Keep track with checklists

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/view-mode-en-dark.png" />
  <img src="docs/images/view-mode-en-light.png" alt="Markdown in edit mode, and the same memo in view mode after pressing Command-E" width="100%" />
</picture>

Press `⌘L` to make a checklist item and click it when it's done. Press `⌘E` for view mode, which shows headings, tables, and checkboxes neatly formatted.

### Send your draft straight to the AI

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/send-en-dark.png" />
  <img src="docs/images/send-en-light.png" alt="Only the text selected in the memo is pasted into Claude Code with Command-Return" width="100%" />
</picture>

`⌘↩` pastes into the input box of the **tab the memo belongs to**. It sends the selected text, or the whole page if nothing is selected. `⇧⌘↩` also presses Enter. If that tab can't be found, the text is copied to the clipboard and never sent to another tab.

### Pick the paper you like

<img src="docs/images/themes-en.png" alt="Eight themes: Standard, Sticky Note, Whiteboard, Blackboard, Dot Grid, Index Card, Blueprint, and Terminal" width="100%" />

A theme changes the lettering as well as the paper. Choose one under **Settings… > Display** in the menu bar.

### And more

- **[Up to 5 pages per tab](docs/usage.md#pages-colors-and-display)**: keep research and drafts apart. There are also six colors, a mini-bar, and adjustable opacity.
- **[Prompt templates](docs/usage.md#templates)**: save the prompts you reuse and insert them when you need them.
- **[Append to Obsidian or a folder](docs/saving.md#keeping-finished-memos-in-your-notes)**: move finished memos into today's note.
- **[Constraints and dead-ends](docs/saving.md#keeping-constraints-and-dead-ends)**: keep your decisions for each repository and add them to your next instruction.
- **[Let the AI read your memo](docs/usage.md#letting-the-ai-read-your-memo)**: ask Claude Code to look at your memo, and it reads the one for its tab. You can hide memos from it.
- **[Privacy Mode](docs/saving.md#hiding-memos-while-screen-sharing)**: hide every memo at once before you share your screen.

## Basics

| To do this | Use |
| --- | --- |
| Open the memo | `!m` |
| **Open the memo while the AI is working** | **`⌃⌥M`** |
| Add text and open the memo | `!m check the API error types` |
| Paste into the original tab / paste and submit | `⌘↩` / `⇧⌘↩` |
| [Submit unfinished checklist items one at a time](docs/usage.md#sending-instructions-one-at-a-time) | `⌥⌘↩` |
| [Send the same text to several tabs](docs/usage.md#sending-the-same-text-to-several-tabs) | The memo's **⋯** menu |
| Make or toggle a checklist item | `⌘L` or click |
| Switch to view mode | `⌘E` |
| Add a page | `⌘T` |
| Close the memo (keeps the text) | `Esc` |
| Clear the page (`⌘Z` undoes it) | `⌘K` |
| Restore a deleted memo or page | `⇧⌘T` |
| [Search memos and commands](docs/usage.md#searching-memos-and-commands) | `⇧⌘P` |
| [Find sent text and send it again](docs/usage.md#sending-text-again) | `⌘Y` |
| [Import terminal output](docs/usage.md#importing-terminal-output) | `⇧⌘I` |

> **While the AI is working, use `⌃⌥M`.** Claude Code queues an `!m` typed during a task and runs it only when the task ends. `⌃⌥M` doesn't go through the input box, so the memo opens right away. QuickMemo must already be running: turn on **Open at Login** under **Settings…** in the menu bar, or run `!m` once first.

Press `⌘/` in a memo to see every shortcut. See [Usage](docs/usage.md) for every command.

## Supported terminals

| Terminal | One memo per tab | Sending with `⌘↩` |
| --- | --- | --- |
| Ghostty, iTerm2, WezTerm, Orca, tmux | Yes | Pasted into the original tab |
| Terminal.app | Yes | Copied to the clipboard |
| Warp (not tested) | One for the whole app | Copied to the clipboard |

`!m` has been tested in Claude Code, Codex CLI, and Antigravity CLI. Gemini CLI has not been tested. See [Supported terminals](docs/terminals.md) for tested versions, split panes, and tmux.

## Good to know

- **Memos are not saved by default.** They are gone once you quit QuickMemo or restart your Mac. To keep them, choose a period under **Settings… > Saving** in the menu bar, from one day to forever. While saving is on, text you send to a terminal is kept in the [send history](docs/saving.md#send-history) too.
- **Saved memos are not encrypted by default.** You can [encrypt the memos and send history](docs/saving.md#encrypting-the-saved-files) saved on your Mac. Copies in iCloud Drive and memos appended to notes cannot be encrypted. If QuickMemo finds an API key or private key in a known format, it [stops saving that memo](docs/saving.md#when-a-secret-is-found), but it cannot catch every secret. Use `!m --no-save` for memos that must never be saved.
- **Accessibility and Input Monitoring are not required.** In Ghostty, iTerm2, and Terminal.app, QuickMemo uses the Automation permission to tell tabs apart, send text, and [import output](docs/usage.md#importing-terminal-output) when you ask for it.

[Saving memos](docs/saving.md) explains when memos disappear, what happens when a tab closes, and how iCloud Drive works.

## Contributing and license

Issues and pull requests are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md) and [CHANGELOG.md](CHANGELOG.md).

Copyright (C) 2026 HR0101. Licensed under the [GNU General Public License v3.0](LICENSE) (`GPL-3.0-only`). Versions up to 0.6.0 were released under the MIT License.

The bundled fonts ([Klee One](https://github.com/fontworks-fonts/Klee), [Yusei Magic](https://github.com/tanukifont/YuseiMagic), and [Yomogi](https://github.com/satsuyako/YomogiFont)) are provided under the [SIL Open Font License 1.1](Resources/Fonts).
