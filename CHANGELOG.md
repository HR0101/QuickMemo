# Changelog

## [0.3.0] - 2026-11-20

### Added
- **Send to Terminal** (`⌘↩` paste / `⇧⌘↩` paste & submit) targeting the originating Ghostty, Orca, or iTerm2 tab (with selection-aware sending and clipboard fallback).
- **Global Hotkey** (`⌃⌥M` default, configurable via menu bar) using Carbon `RegisterEventHotKey` without requiring Accessibility permissions.
- **Per-Tab Color Tags** (`⌘1`–`⌘6`, `--color`), **Window Opacity** (`⌘[` / `⌘]`), and **Mini-Bar Collapse** (`⌘M`).
- **Lightweight Markdown Highlighting**, **Interactive Checklists** (`⌘L` or click `[ ]` / `[x]`), list auto-continuation on `Return`, and `Tab` / `⇧Tab` indentation.
- **Sub-Pages per Terminal Tab** (up to 5 pages: `⌘T`, `⌘⇧[`, `⌘⇧]`, `⌘⇧W`, `--page`).
- **Markdown Export** (`⌘S`, `⌘⇧S`, `--export`) with configurable quick-export directory.
- **Automatic English / Japanese UI Localization** and **macOS Universal Binary** (`arm64` + `x86_64`).

## [0.2.0] - 2026-11-20

### Added
- **Per-Tab / Per-Window Sticky Memos** tracking active tabs in Ghostty and Orca (plus Terminal.app, iTerm2, and WezTerm).
- Auto-hide when switching to other apps or unopened tabs, and auto-restore without stealing focus.
- Per-tab window frame memory, isolated undo stacks, and `-l` / `-c -a` CLI options.

## [0.1.0] - 2026-11-19

### Added
- Initial non-blocking `!memo` / `!m` CLI launcher and native macOS floating scratchpad window.
