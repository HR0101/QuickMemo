<div align="center">

# QuickMemo

**A sticky note for every terminal tab.**

A macOS notepad that floats next to Claude Code, Codex CLI, and Antigravity CLI.<br />
Write down what you want the AI to do, then send it one item at a time.

[English](README.md) · [日本語](README.ja.md)

[![CI](https://github.com/HR0101/QuickMemo/actions/workflows/ci.yml/badge.svg)](https://github.com/HR0101/QuickMemo/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/HR0101/QuickMemo?color=0A84FF)](https://github.com/HR0101/QuickMemo/releases)
[![macOS 13+](https://img.shields.io/badge/macOS-13%2B-0A84FF)](#install)
[![License: GPL v3](https://img.shields.io/badge/License-GPLv3-0A84FF)](LICENSE)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/demo-en-dark.gif" />
  <img src="docs/images/demo-en-light.gif" alt="Each press of Option-Command-Return sends the next unfinished item in the memo to the AI and checks it off. Switching tabs switches the memo too" width="100%" />
</picture>

<sub>The memos are real captures. The terminal is a simplified illustration.</sub>

</div>

## Install

```bash
brew install --cask HR0101/tap/quickmemo
```

QuickMemo is not signed with a paid Apple Developer ID, so macOS blocks it until you allow it. Once you have checked that you trust this project, run **the `xattr` command that Homebrew prints after installing**. You need to do this again after each upgrade.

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

## Getting started

1. Type `!m` in your AI CLI to open that tab's memo. In a regular shell, type `m`.
2. Write what you want the AI to do. `⌘L` turns the line into a checklist item.
3. Press `⌥⌘↩` (Option-Command-Return) to submit the items one at a time, from the top. Each item is checked off once it is sent. QuickMemo cannot send to Terminal.app or Warp, so there the item is copied to the clipboard instead.

> **While the AI is working, press `⌃⌥M` (Control-Option-M) instead of typing `!m`.** Claude Code holds an `!m` typed during a task until the task ends, but `⌃⌥M` opens the memo right away. It works only while QuickMemo is running, so consider turning on **Open at Login** under **Settings…** in the menu bar.

## Features

### A memo for each tab

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/tabs-en-dark.png" />
  <img src="docs/images/tabs-en-light.png" alt="The api tab shows a blue memo and the docs tab shows a green one" width="100%" />
</picture>

This is one window before and after switching tabs. Each tab remembers its memo's text, position, and color. Memos hide when you move to another app and come back when you return to the terminal, without taking keyboard focus.

### Working with the AI

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/send-en-dark.png" />
  <img src="docs/images/send-en-light.png" alt="Option-Command-Return sends an item and its details to Claude Code. In the memo, the item is checked off and a message says one item is left" width="100%" />
</picture>

- **Hand over one item at a time**: `⌥⌘↩` [submits the first unfinished item](docs/usage.md#sending-instructions-one-at-a-time) along with the details under it.
- **Send a draft**: `⌘↩` pastes the selected text into the input box, or the whole page if nothing is selected. `⇧⌘↩` submits it too.
- **Let the AI read it**: ask Claude Code to "look at my memo", and it reads the memo for its tab. [Install the skill](docs/usage.md#letting-the-ai-read-your-memo) once first.

Whichever shortcut you use, text goes to the tab the memo belongs to. If that tab can't be found, the text is copied to the clipboard and never sent to another tab.

### Markdown and themes

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/view-mode-en-dark.png" />
  <img src="docs/images/view-mode-en-light.png" alt="Markdown in edit mode, and the same memo in view mode after pressing Command-E" width="100%" />
</picture>

Press `⌘E` for view mode, which shows headings and tables neatly formatted. You can click checkboxes in either mode.

<img src="docs/images/themes-en.png" alt="Eight themes: Standard, Sticky Note, Whiteboard, Blackboard, Dot Grid, Index Card, Blueprint, and Terminal" width="100%" />

There are eight themes, and the lettering changes along with the paper. Choose one under **Settings… > Display** in the menu bar.

### And more

| Purpose | Features |
| --- | --- |
| Write | [Up to 5 pages per tab](docs/usage.md#pages-colors-and-display), [templates](docs/usage.md#templates), [files and images](docs/usage.md#adding-files-and-images), [importing terminal output](docs/usage.md#importing-terminal-output) |
| Send | [The same text to several tabs](docs/usage.md#sending-the-same-text-to-several-tabs), [sending again from history](docs/usage.md#sending-text-again) |
| Keep | [Saving and restoring](docs/saving.md), [appending to Obsidian or other notes](docs/saving.md#keeping-finished-memos-in-your-notes), [constraints and dead-ends](docs/saving.md#keeping-constraints-and-dead-ends) |
| Hide | [Privacy Mode](docs/saving.md#hiding-memos-while-screen-sharing), [memos the AI cannot read](docs/usage.md#memos-the-ai-should-not-see) |
| Connect | [JSON output for other tools](docs/usage.md#using-quickmemo-from-other-tools), [how far each AI is](docs/usage.md#seeing-how-far-each-ai-is) |

## Everyday keys

| To do this | Press |
| --- | --- |
| Open the memo | `!m` (`⌃⌥M` while the AI is working) |
| Make or toggle a checklist item | `⌘L` |
| Submit the next item | `⌥⌘↩` |
| Paste / paste and submit | `⌘↩` / `⇧⌘↩` |
| Switch to view mode | `⌘E` |
| [Search memos and commands](docs/usage.md#searching-memos-and-commands) | `⇧⌘P` |
| Close the memo (keeps the text) | `Esc` |

Press `⌘/` in a memo to see the rest. [Usage](docs/usage.md) covers every command.

## Supported terminals

| Terminal | One memo per tab | Sending from the memo |
| --- | --- | --- |
| Ghostty, iTerm2, WezTerm, Orca, tmux | Yes | Straight to the original tab |
| Terminal.app | Yes | Copied to the clipboard |
| Warp (not tested) | One for the whole app | Copied to the clipboard |

QuickMemo has been tested with Claude Code, Codex CLI, and Antigravity CLI. Gemini CLI has not been tested. See [Supported terminals](docs/terminals.md) for tested versions and split panes.

## Saving and permissions

- **Memos are not saved by default.** They are gone once you quit QuickMemo or restart your Mac. To keep them, choose a period under **Settings… > Saving** in the menu bar. While saving is on, text you send is kept in the [send history](docs/saving.md#send-history) too.
- **Saved memos are not encrypted by default.** You can [encrypt the memos and send history](docs/saving.md#encrypting-the-saved-files) saved on your Mac, but not copies in iCloud Drive or memos appended to notes.
- **Be careful with secrets.** If QuickMemo finds an API key or private key in a known format, it [stops saving that memo](docs/saving.md#when-a-secret-is-found), but it can miss some. Open a memo with `!m --no-save` if it must never be saved.
- **Accessibility and Input Monitoring are not required.** In Ghostty, iTerm2, and Terminal.app, QuickMemo uses the Automation permission to tell tabs apart, send text, and [import output](docs/usage.md#importing-terminal-output) when you ask for it.

[Saving memos](docs/saving.md) explains when memos disappear, what happens when a tab closes, and how iCloud Drive works.

## Contributing and license

Issues and pull requests are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md) and [CHANGELOG.md](CHANGELOG.md).

Copyright (C) 2026 HR0101. Licensed under the [GNU General Public License v3.0](LICENSE) (`GPL-3.0-only`). Versions up to 0.6.0 were released under the MIT License.

The bundled fonts ([Klee One](https://github.com/fontworks-fonts/Klee), [Yusei Magic](https://github.com/tanukifont/YuseiMagic), and [Yomogi](https://github.com/satsuyako/YomogiFont)) are provided under the [SIL Open Font License 1.1](Resources/Fonts).
