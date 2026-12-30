# Changelog

## [0.16.1] - 2026-12-31

### Added
- An app icon: a sticky note with `!m` on it. It appears in Finder, System Settings, and dialogs.

## [0.16.0] - 2026-12-31

### Added
- Keys for PyPI, Docker, SendGrid, DigitalOcean, Databricks, Shopify, Notion, Linear, Atlassian, Groq, xAI, Replicate, Perplexity, and Google OAuth are recognized as secrets.
- `⇧⌘↩` asks before sending text that contains a secret, and pasting one with `⌘↩` shows a notice.
- In view mode, `Tab` and `⇧Tab` select a checkbox, and `Space` or `⌘L` toggles it.
- Edit mode now shows italic, strikethrough, links, and `__bold__`, following the same rules as view mode.
- The menu bar shows when QuickMemo cannot receive commands or register the global shortcut, and lets you try again or choose another one.
- `terraform destroy`, `kubectl delete`, `gh repo delete`, `git branch -D`, `docker system prune`, `find -delete`, `aws s3 rm --recursive`, and similar commands are confirmed before they are run.

### Changed
- When `m` runs in a tab you are not viewing, or while you are using another app, QuickMemo no longer comes to the front. The text is added to that tab's memo and shown when you go there. If QuickMemo cannot tell which tab you are viewing, it shows the memo as before.
- Choosing **Do Not Save** asks before it deletes saved memos and the send history.
- Messages from `m` that were only in English are now shown in Japanese on a Mac set to Japanese.
- Typing in a long memo is much faster: only the lines that changed are redrawn.
- `⌘Z` after `Return`, `Tab`, or `⌘L` undoes only that change, near the cursor.

### Fixed
- Clicking `- [ ]` inside a code block rewrote the code, and lines in `~~~` blocks looked like headings in edit mode.
- Runs of variation selectors and joiners, direction marks, and invisible operators, which can hide text from you, are removed before sending.
- `⇧⌘C`, `m -y`, and the copy button of a code block ask clipboard history apps not to keep a secret, and do not send it to your other devices.
- In tmux and WezTerm, if the text was pasted but Enter could not be pressed, QuickMemo said that the text was copied. It now says that the text was pasted but not submitted, and leaves the clipboard alone.
- A memo that expired while it was on screen was removed from the saved file.
- A memo across two displays could move to the display that showed less of it.
- On a small display, part of the settings window was cut off. It now scrolls.
- `install.sh` could leave you without the app if it stopped partway.
- Placeholder text and the character count were hard to read in some themes, and some buttons had no name, or only an English one, for VoiceOver.
- In Japanese, `Esc` did not cancel the dialogs for naming and replacing a template.

## [0.15.0] - 2026-12-31

### Added
- The window size and the font size are remembered, for memos you create later and after a restart.
- `m --export --page <n>` exports only that page.

### Changed
- When an AI or a script runs `m` while you are using QuickMemo, the memo on screen, your cursor, and text you are composing are left alone. The text is added to its own tab's memo.
- `--print`, `--copy`, `--export`, and `-c` with a `--page` that does not exist now fail instead of using another page or doing nothing.

### Fixed
- `m -c` and `m -H` could clear or close the current tab's memo instead of the memo of the tab they ran in.
- A saved file that could not be opened, or that a newer version had saved, was treated as empty and could be overwritten. Saving now stops until it can be read. Damaged files are all kept, and QuickMemo shows where they are. The same applies to the send history.
- Text sent while QuickMemo was starting could be added twice if macOS was asking for permission.
- Piped text that was not UTF-8 was dropped without a message. Shift_JIS, EUC-JP, and UTF-16 are now read, and unreadable characters are replaced and reported.
- Text over the 1 MB limit failed with an unclear message, some failed commands printed nothing, and a connection blocked by a sandbox was reported as "QuickMemo is not running".

## [0.14.1] - 2026-12-30

### Changed
- `⇧⌘↩` and `⌥⌘↩` now follow your AI CLI's own key settings in Ghostty and tmux. If you have remapped Enter to insert a newline in Claude Code, Codex CLI, or Antigravity CLI, QuickMemo presses the key you use to submit. **Submit Key for Claude Code** is now **Automatic** unless you have chosen a key.
- An empty memo no longer lists shortcuts. Press `⌘/` to see them.

## [0.14.0] - 2026-12-30

### Added
- **Let the AI read your memo**: `quick-memo --for-ai` prints every page of the memo for the tab the AI CLI is in. If the tab cannot be identified, it prints nothing instead of using another tab's memo. Nothing is handed over in Privacy Mode, and pages containing a secret are left out. With the skill in `skills/quickmemo`, Claude Code runs it when you say "look at my memo".
- **Hide This Memo from AI** in the memo's **⋯** menu: `--for-ai`, `--print`, `--copy`, `--export`, `--done`, `--find`, and `--save-template` no longer hand over that memo's text. Saved files, iCloud copies, and notes are not protected by this.
- **Keyboard shortcut list**: press `⌘/` in a memo, or choose **Keyboard Shortcuts** in the **⋯** menu, to see every shortcut, including your own shortcut for opening the memo. You can also add a button for it at the top right under **Choose Buttons…**.

## [0.13.1] - 2026-12-30

### Fixed
- QuickMemo no longer keeps asking the terminal for its current tab when the only memo left does not belong to a tab, such as the one shown when you open the app directly.

## [0.13.0] - 2026-12-30

### Added
- **Add files and images**: drag files or folders from Finder into a memo, or paste them with `⌘V`, to insert `@relative/path` based on the folder the memo's tab is working in. Files elsewhere become escaped absolute paths. A copied image, such as a screenshot, is saved as a PNG in a private temporary folder and its path is inserted. Pasting the path of a file in the working folder also turns it into the `@` form.
- **Template variables**: `{{cwd}}`, `{{branch}}`, `{{git_status}}`, `{{git_diff_stat}}`, `{{clipboard}}`, `{{date}}`, and `{{time}}` are filled in when you insert a template from the menu or with `!m --template`, and `$CURSOR` sets where the cursor goes. Outside a Git repository, the text says so instead of failing.
- **One note per repository**: under **Settings > Saving > Which Note**, **Done** can append to a note for each repository or each worktree instead of the daily note. **Add Tags and Branch** adds a tag and the branch to each memo, and properties to new repository notes. **Open the Note for This Memo** opens it, in Obsidian if it is in a vault.
- **What changed in Git after you sent**: when a memo is shown again and the branch, commit, or number of changed files is different from when you last sent text, one line at the bottom of the memo says so. Turn it off under **Settings > General**.
- **JSON output and `--status`** for other tools: `--json` works with `--list`, `--print`, `--find`, and `--templates`, and `--status` prints the open and completed task counts of a tab, for example in Starship or the tmux status bar. These commands only read memos and never start QuickMemo.
- **Send to Several Tabs** in the memo's **⋯** menu: paste or run the same text in every tab you choose, without bringing the terminal to the front or using the clipboard. Tabs that could not be reached are listed.
- **See how far each AI is**: with hooks in Claude Code or Codex CLI that run `quick-memo --agent running` and `--agent done`, the memo list and `--json` show whether the AI in each tab is working or finished, and how many checklist items are left.
- **`m config`**: show every setting (`--json` for other tools), find values that cannot be used with `config validate`, and back up the settings you changed with `config export`.
- **`install.sh --release latest`**: downloads a release, checks its SHA-256, and installs it. `install.sh` is now a separate file on the release page too.
- **Encrypt Saved Memos and Send History** under Settings > Saving (off by default): encrypts `memos.json` and `history.jsonl` with AES-256-GCM, using a key in your login keychain. After each update, macOS asks you to allow keychain access. If the key cannot be used, the files are left untouched and saving stops until you try again. iCloud copies, notes, and exported files are not encrypted.
- **Constraints and dead-ends** for each repository: write `Constraint:` or `Dead-End:` lines (or `制約:` and `却下案:`) in a memo, then record them from the **⋯** menu. Later, insert a summary of 2–3 lines before you send an instruction, or export them to a separate decision log in your notes folder. Records stay on your Mac, unencrypted, even when saving memos is off.
- **tmux panes**: `!m` inside tmux opens a memo for that pane, in any terminal. It follows window and pane switches, `⌘↩` puts text straight into the pane, and output can be imported, all without a permission or any change to your tmux settings.
- **`m doctor`** checks versions, the signature, file permissions, the connection to QuickMemo, the terminal, and Automation permission, and says how to fix problems. `--copy` copies the result without paths, your user name, or tab IDs. To write just the word "doctor" in a memo, use `m -- doctor`.
- **Help with Automation permission**: when QuickMemo is not allowed to control the terminal, the memo says so instead of only copying the text, and the warning in the menu bar explains how to fix it.
- **First steps** are shown in an empty memo until you send text for the first time.
- **Shell completion** for zsh, bash, and fish: options, colors, page numbers, and template names. Homebrew installs it; otherwise see `quick-memo --completions`.
- **Export every memo**: `m --export --all [folder]` saves each tab's memo to its own file without overwriting anything.
- **`uninstall.sh`** removes what `install.sh` installed. Saved memos and settings are kept unless you add `--delete-data`.

### Changed
- **Memos stay visible when you switch to Finder**, so that you can drag files into them. Switching to any other app still hides them.
- **Inside tmux, `!m` now opens the pane's memo** instead of the terminal tab's. A memo opened before this update stays in **Tab Memos**.

### Fixed
- `m --export` with a relative path now saves in the folder you ran it from.

## [0.12.0] - 2026-12-29

### Added
- **Send History** (`⌘Y` or the memo's **⋯** menu): find text you sent to a terminal, then insert it into the memo, paste it, or submit it again. It is kept only while saving memos is on, for the same period, in an unencrypted file on your Mac. Text from memos marked `--no-save` and text containing a secret is left out. Clearing a memo does not clear the history; use **Settings > Saving > Send History**.
- **Import Terminal Output** (`⇧⌘I` or the memo's **⋯** menu): inserts the text shown in the memo's tab as a code block. In Ghostty, it takes the selection, or the last 50 lines if nothing is selected. WezTerm, Terminal.app, iTerm2, and Orca give the last lines shown. Ghostty can only hand over text through the clipboard, so its contents are put back afterwards.
- **Search memos and commands** with `⇧⌘P`: find any page in every open tab and in restored memos, or run a command such as pinning, view mode, an export, or a template by name. `⌘↩` pastes the page into the current terminal without opening it. Start with `>` to list only commands.
- **Move, merge, and split pages** from the memo's **⋯** menu: move the selected text to a new page, append a page to the one before it, or move a page to another tab's memo. A page moved to another tab keeps its undo history, and a full memo takes the text on its last page.
- **Name a tab** with **Rename This Tab…** in the memo's **⋯** menu or `!m --name <text>`. The name replaces the terminal's changing tab title in the memo, the memo list, search, exports, notes, and iCloud Drive. It stays after you clear the memo, and after a restart if saving is on.
- **See what is on each page**: point at a page number to see its first line and number of lines. **Move Left** and **Move Right** in the **⋯** menu change the page order.
- **Restore a memo that does not fit**: when `!m --restore` would exceed the 5-page limit, add `--merge` to append the extra pages to the last page, or `--keep-rest` to move only the pages that fit and keep the rest saved. Choosing a memo in **Tab Memos** asks which one you want instead of opening it separately.

## [0.11.0] - 2026-12-29

### Added
- **Send & Submit Next Item** (`⌥⌘↩` or the memo's **⋯** menu): sends the first unfinished checklist item on the page, with its indented details, and checks it off once it reaches the original tab. The memo stays in front, so you can press it again for the next item, and `⌘Z` unchecks the item.
- **Submit Key for Claude Code** under Settings > General (Enter by default): choose `⌃Enter` if you have remapped Enter to insert a newline in Claude Code, so that `⇧⌘↩` and `⌥⌘↩` submit the text. Works in Ghostty. Tabs running anything else still get Enter.
- **Tidy completed items** (**Completed Items** in the memo's **⋯** menu): **Move to End** (`⇧⌘L`) moves finished checklist items to the end of their list, and **Delete** removes them. Indented details and sub-items move together, unfinished sub-items are never deleted, and one `⌘Z` undoes it.
- **Copy button on code blocks** in view mode: one click copies the code without the fence lines or the last line break. The language written after the fence (such as `bash`) is shown next to the button.
- **Markdown shortcuts** in edit mode: `⌘B` bold, `⌘I` italic, `⇧⌘X` strikethrough, and `⌥⌘C` inline code. They mark the selection, or remove the marks if they are already there. With several lines selected, each line is marked after its list, heading, or quote marks.
- **Move and duplicate lines**: `⌥↑` / `⌥↓` move the current or selected lines, and `⇧⌥↑` / `⇧⌥↓` duplicate them.
- **Paste a URL onto selected text** to turn the text into a link (`[text](URL)`). Text in code, existing links, and selected URLs are replaced as before.

### Changed
- **Any key combination as the global shortcut**: click **Change…** under **Settings > General > Global Shortcut** and press the keys. Combinations that would block typing, common app shortcuts, or QuickMemo's own shortcuts are rejected with a reason. Your current choice is kept.

## [0.10.0] - 2026-12-29

### Added
- **Restore Deleted Memo** (`⇧⌘T`, the memo's **⋯** menu, **Tab Memos** in the menu bar, or `!m --undelete`): brings back the last 10 memos or pages you cleared or closed, including memos deleted with their tab or by clearing every tab. They are kept in memory only and are gone when QuickMemo quits.
- **Confirm Before Running Risky Commands** under Settings > General (on by default): `⇧⌘↩` asks first when the text contains a command such as `rm -rf`, `sudo`, `| sh`, or `git push --force`, or when the tab looks like a root, SSH, or production session. You can still paste without running.
- **Hide Memos When the Screen Locks or the Mac Sleeps** under Settings > General (off by default): turns on Privacy Mode when the screen locks, the Mac sleeps, or you switch to another macOS user. Memos stay hidden after you come back until you turn Privacy Mode off from the menu bar.
- **Memos with secrets are not saved.** When a memo contains an API key, token, JWT, or private key in a known format, it is kept out of the saved file, iCloud Drive, search, and your notes, and copies already saved on your Mac or in iCloud Drive are removed. A shield at the top right of the memo tells you why, and **Save This Memo Anyway** or `!m --allow-save` allows it. Detection runs only on your Mac. Memos that were already saved stay saved.

### Security
- Invisible characters are removed from text before it is sent to a terminal: control characters such as ESC, bidirectional overrides, zero-width spaces, and hidden tag characters. The memo shows how many were removed and is not changed. Emoji and scripts that need joiners are sent as is.
- The app and the `quick-memo` command now check that the other end of their connection belongs to the same macOS user, and refuse it otherwise.
- Text copied to the clipboard because it could not be sent to the original tab is marked so that clipboard managers skip it. If it contains a secret, it is kept off Universal Clipboard and removed after 30 seconds unless you copy something else first.

## [0.9.0] - 2026-12-29

### Added
- **Themes** under Settings > Display: Sticky Note, Whiteboard, Blackboard, Dot Grid, Index Card, Blueprint, and Terminal, each with its own paper and lettering. The default look is unchanged. Whiteboard becomes Blackboard in Dark Mode, and color tags change the paper color in Sticky Note.
- Three bundled Japanese fonts for the themes, Klee One, Yusei Magic, and Yomogi, under the SIL Open Font License 1.1. The app is about 16 MB larger, and a font is loaded only when it is needed.

### Fixed
- A memo's color dot and line kept the previous shade after switching between light and dark mode.

## [0.8.0] - 2026-12-29

### Added
- **Keep Forever** under Settings > Saving: saved memos stay until you clear them. Saving is still off by default.
- **Also Copy to iCloud Drive** under Settings > Saving (off by default): writes each memo to `iCloud Drive/QuickMemo` as a Markdown file you can read on an iPhone. It is one-way, works with saving off, and clearing a memo removes its file. Files are not encrypted, and memos marked "Don't Save" are never copied.
- **When a Terminal Tab Closes** under Settings > Saving: keep the memo (default), delete it, or append it to notes and clear it. An existing "Append and Clear When a Tab Closes" setting is carried over. Closed tabs are detected in Ghostty 1.4, WezTerm, iTerm2, and Terminal.app.
- **Open at Login** under Settings > General (off by default): QuickMemo waits in the menu bar without showing a memo, so `⌃⌥M` works without running `!m` first.
- **Settings window** (**Settings…** in the menu bar, or `⌘,` in a memo): every preference in one place, on the General, Display, and Saving tabs. QuickMemo still has no Dock icon.
- **Buttons Shown in Memo** under Settings > Display: choose which buttons and counters appear at the top right of a memo, or show them only while pointing at the memo.

### Changed
- The top right of a memo now shows only the send button and a **⋯** menu, which holds every other action. Shortcuts are unchanged. Bring back any button with **Choose Buttons…** in that menu.
- Memo shortcuts such as `⌘K` no longer act on the memo while another QuickMemo window, such as a save panel, is in use.
- The menu bar menu is grouped into six entries. Actions for the current memo moved to **This Memo**, and preferences to the settings window. Problems with saving are shown at the top.
- QuickMemo no longer asks the terminal for its current tab several times a second while there is no memo to show, which saves power. `⌃⌥M` and the menu bar look up the current tab when you use them.

### Fixed
- `⌘↩` and `⇧⌘↩` did nothing in the memo while Caps Lock was on, or when pressed with the keypad's Enter.

### Documentation
- Rewrote the README around what QuickMemo does, with new images and a demo for light and dark mode. Details moved to [Usage](docs/usage.md), [Supported terminals](docs/terminals.md), and [Saving memos](docs/saving.md).
- Explained how to open a memo with `⌃⌥M` while the AI is working, when Claude Code queues `!m`.

## [0.7.0] - 2026-12-29

### Added
- **View Mode** (`⌘E`, or the book button in the memo's header): shows headings, lists, quotes, code, tables, and links as formatted Markdown. Checkboxes can still be clicked, and `⌘↩` sends the original Markdown. Each memo remembers its mode.
- While text is selected, the memo's header shows how much is selected, and the right-click menu can send just that part to the terminal. `⌘↩` works as before.

### Changed
- **License**: QuickMemo is now licensed under the GNU General Public License v3.0 (`GPL-3.0-only`). Versions up to 0.6.0 remain available under the MIT License.
- When a narrow memo has many sub-pages, the header hides the character count and the clear, copy, and pin buttons in that order instead of forcing the memo wider. Their shortcuts keep working.

### Fixed
- Pressing `Esc` in the memo while the find bar was open raised an internal error. It now closes the find bar.
- `**Bold**` Japanese text looked almost the same as regular text in the editor. It is now clearly bold.

## [0.6.0] - 2026-12-27

### Added
- **Append to Notes**: choose an Obsidian vault or any folder in the menu bar, and finished memos are appended to today's daily note (or a file per day) and cleared with `⇧⌘D`, the memo's check mark, or `!m --done`. A memo is cleared only after it has been written.
- Optionally, memos are appended and cleared when their tab closes (Ghostty 1.4, WezTerm, iTerm2, and Terminal.app; off by default).
- **Privacy Mode**: hides every memo with one click (`⇧⌘H`, the memo's header, or the menu bar) and keeps them hidden until you turn it off, including after a restart.
- **Exclude Memos from Screen Sharing and Recording** in the menu bar (off by default).

### Security
- **Orca**: a one-line memo starting with `--` was read as options of the `orca` command, so text such as `--terminal=...` could change where a memo was sent. Memo text is now always passed as a value.
- Exported Markdown files, and folders created for them, are readable only by you. Existing folders keep their permissions, and files exported earlier are not changed.
- Half-written copies of saved memos left by a crash are removed at the next launch, or when saving is turned off.

### Fixed
- **Orca**: `⇧⌘↩` sent multi-line text line by line, so a shell ran each line separately. It now arrives as one paste followed by Enter.
- A terminal that stops responding no longer piles up tab queries and delays sending.

## [0.5.2] - 2026-12-27

### Fixed
- **iTerm2**: pasting a multi-line memo with `⌘↩` into a shell ran every line except the last. Multi-line text now arrives as one paste, and nothing runs until you press Enter.

### Documentation
- Recorded test results for iTerm2, Terminal.app, and Antigravity CLI.

## [0.5.1] - 2026-12-27

### Fixed
- **Orca**: memos did not follow tab switches unless QuickMemo happened to be running from the workspace on screen. QuickMemo now asks Orca which workspace is visible.

## [0.5.0] - 2026-12-27

### Added
- **Saving memos** (off by default): keep memos for 1, 7, or 30 days and restore them after a restart. Memos return to their tab only while the same terminal process is running; otherwise move them with `--restore` or the menu bar.
- `--no-save` and "Don't Save This Tab's Memo" keep sensitive memos off the disk until QuickMemo quits.
- **Search** (`--find`, `--since`) across the title, text, and update time of saved memos.
- **Prompt templates** (`--template`, `--save-template`, `--templates`, `--delete-template`, and the menu bar).

### Fixed
- When a terminal quit while QuickMemo kept running, its memos stayed on the old tab IDs. A new terminal that reused an ID (WezTerm pane IDs start at 0 every time) could show the old memo and receive text sent from it. These memos are now kept separately and can be moved with `--restore`.

## [0.4.0] - 2026-12-27

### Added
- **Homebrew Cask** generation (`scripts/generate-cask.sh`), attached to each release, plus an install / launch / upgrade / uninstall check in CI.
- **WezTerm**: follows pane switches and sends directly to the originating pane.
- **Warp**: detected as a terminal, with one app-wide memo and clipboard sending.
- The menu bar warning for missing Automation permission now also covers iTerm2 and Terminal.app.

### Changed
- When the originating tab cannot be identified, text is copied to the clipboard instead of being sent to the front tab.

### Fixed
- **Send to Terminal** could paste into a different tab: iTerm2 always used the current session, Ghostty fell back to the front window when the tab was closed, and Terminal.app memos could go to another terminal app.
- Memos opened from an AI CLI running in a background Ghostty tab were attached to the front tab.
- iTerm2 could be mistaken for Terminal.app, and its session ID did not match the one used for tab tracking.
- Terminals launched from another terminal app (such as VS Code) could be attributed to that app.
- A hung `orca` command could block sending indefinitely.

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
