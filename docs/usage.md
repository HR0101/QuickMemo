# Usage

[English](usage.md) · [日本語](usage.ja.md) · [Back to README](../README.md)

## Commands

Inside an AI CLI, start with `!`. In a regular shell, run `m` or `memo` without it.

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
!m --undelete                      # Bring the last deleted memo back into the current tab
!m --restore                       # Move the latest restored memo into the current tab
!git diff --stat | m -             # Append piped stdin to current tab's memo
```

### All options

| Option | Description |
| --- | --- |
| `-r, --replace` | Replace current page instead of appending text |
| `--page <1..5>` | Target sub-page (`1..5`) in the current terminal tab. Adding text creates the page if needed; `--print`, `--copy`, `--export`, and `-c` fail if it does not exist |
| `--color <name>` | Set color tag (`none`, `blue`, `green`, `amber`, `red`, `purple`) |
| `--name <text>` | [Name the tab](#naming-a-tab) (`""` goes back to the terminal's name) |
| `--export [path]` | Export current tab's memo to a Markdown file |
| `--export --all [folder]` | Save every tab's memo to its own file (creates the folder if needed and never overwrites a file) |
| `--completions <shell>` | Print a [completion](#completing-commands) script (`zsh`, `bash`, or `fish`) |
| `--done` | Append the whole memo to the [note folder](saving.md#keeping-finished-memos-in-your-notes), then clear it |
| `-c, --clear` | Clear current tab's memo (combine with `-a/--all` or `-o/--open`) |
| `-t, --toggle` | Toggle current tab's memo window visibility |
| `-H, --hide` | Hide current tab's memo window (keep contents in RAM) |
| `-p, --print` | Print current tab's memo to stdout |
| `-y, --copy` | Copy current tab's memo to clipboard |
| `-l, --list` | List all tabs holding active memos |
| `--status` | Print the open and completed task counts of the current tab [on one line](#using-quickmemo-from-other-tools) (nothing without a memo) |
| `--json` | Print [JSON](#using-quickmemo-from-other-tools) with `--list`, `--status`, `--print`, `--find`, or `--templates` |
| `--tab <id>` | With `--status` or `--print --json`: another tab (`active` is the last used one) |
| `--for-ai` | Print every page of the current tab's memo [for an AI CLI](#letting-the-ai-read-your-memo) |
| `--agent <state>` | Report the state of the AI CLI in the tab (`running`, `done`, or `idle`), [for hooks](#seeing-how-far-each-ai-is) |
| `doctor` | [Check](terminals.md#checking-your-setup) permissions, the connection, and the terminal (`--copy` copies the result without paths) |
| `config` | [Show the settings](#checking-the-settings) (`--json` for JSON, `config validate` to check them, `config export` to back them up) |
| `--pin` / `--unpin` | Toggle always-on-top floating state for the current tab |
| `--no-focus` | Open or update memo without stealing focus from terminal |
| `-, --stdin` | Read text from stdin and append to current tab's memo |
| `-q, --quit` | Quit QuickMemo background app (discards all memos unless saving is on) |
| `-f, --find <text>` | Search saved memos by title and text, newest first |
| `--since <when>` | Only memos updated since, e.g. `7d`, `12h`, or `2026-12-27` (works with or without `--find`) |
| `--restore [id]` | Move a restored memo into the current tab (the most recent one if `id` is omitted) |
| `--merge` / `--keep-rest` | When `--restore` would exceed 5 pages, [append to the last page / move only what fits](saving.md#when-there-are-more-than-5-pages) |
| `--undelete` | [Bring the last deleted memo back](saving.md#bringing-back-a-deleted-memo) into the current tab (until QuickMemo quits) |
| `--no-save` / `--allow-save` | Keep the current tab's memo off the disk until QuickMemo quits / allow saving again, even if it contains a [secret](saving.md#when-a-secret-is-found) |
| `--template <name>` | Insert a prompt template into the current page |
| `--templates` | List prompt templates |
| `--save-template <name>` | Save the current page as a template (`-r` to overwrite) |
| `--delete-template <name>` | Delete a template |

### Completing commands

Type `m --co` and press Tab to complete options, colors, template names, and more. With Homebrew, this works without any setup if completion is on in your shell.

| Shell | Setup with the other install methods |
| --- | --- |
| zsh | `eval "$(quick-memo --completions zsh)"` in `~/.zshrc`, after `compinit` |
| bash | `eval "$(quick-memo --completions bash)"` in `~/.bash_profile` |
| fish | `quick-memo --completions fish \| source` in `~/.config/fish/config.fish` |

### Commands from a tab you are not viewing, or while you are writing

If an AI or a script runs `m` in a tab you are not viewing, QuickMemo does not come to the front. While you are using QuickMemo, the memo on screen and your cursor also stay where they are.

- **From another tab**: the text is added to that tab's memo, which is shown when you go there. The same applies while you are using another app, or when the command runs in a tmux pane that no terminal is showing.
- **To the memo on screen**: the text is added at the end. If you are composing Japanese or other text with an input method, it is added after you confirm it.
- **When you run `!m` in the tab you are viewing**: that tab's memo is shown, ready for typing.
- **When QuickMemo cannot tell which tab you are viewing**: the memo is shown. In Warp and other [terminals](terminals.md) whose tabs cannot be told apart, every tab counts as viewed while the app is in front. For scripts that should not interrupt you, add `--no-focus`: the memo appears, but typing stays in the terminal.

### When a command fails

The reason goes to standard error, and the exit status is nonzero.

- **No answer**: the command was delivered and will run later, so you do not need to run it again. Check whether macOS is asking for permission.
- **Connection blocked**: inside an AI CLI's sandbox, commands may not be able to reach QuickMemo.
- **Too large**: one command can hand over up to 1 MB of text, and `--print` can read up to 1 MB.
- **Input that is not UTF-8**: Shift_JIS, EUC-JP, and UTF-16 on standard input are read too. Characters that cannot be read become “�”, and you are told so.

## Opening a memo while the AI is working

Claude Code queues an `!m` typed during a task and runs it only when the task ends. Until then, open the memo in one of these ways:

- **`⌃⌥M`** works from any app. Press it again to return to the terminal. In a tab without a memo, it opens a new one for that tab.
- **Menu bar**: choose **Show Current Tab Memo** from the icon.

Both need QuickMemo to be running. Turn on **Open at Login** under **Settings…** in the menu bar to have it ready after you log in: it waits in the menu bar without showing a memo. If QuickMemo isn't running, run `m` in a shell in another tab.

If `⌃⌥M` conflicts with another app, click **Change…** under **Settings > General > Global Shortcut** and press a new shortcut.

- Use any combination that includes `⌃`, `⌥`, or `⌘`, or one of `F1`–`F20`. Combinations with only `⌘`, such as `⌘C`, and keys used in a memo can't be registered.
- Settings tells you when macOS uses the same shortcut. macOS does not report shortcuts used by other apps, so if the memo doesn't open, choose another one.

## Shortcuts

To see this list in the app, press `⌘/` in a memo or choose **Keyboard Shortcuts** in its **⋯** menu. Press `⌘/` again or `Esc` to close it. To keep a button for it at the top right, select **Keyboard Shortcuts** under [Choose Buttons…](#pages-colors-and-display).

| Category | Shortcut | Action |
| --- | --- | --- |
| **Focus & Send** | `⌃⌥M` (global) | Open/focus current tab's memo, or return focus to terminal *(change it in Settings)* |
| | `⌘↩` | Paste selection (or full page) into originating terminal |
| | `⇧⌘↩` | Paste selection (or full page) and submit it |
| | `⌥⌘↩` | Paste the [next instruction](#sending-instructions-one-at-a-time) (first unfinished checklist item) and submit it |
| | `Esc` / `⌘W` | Close current tab's memo (keep in memory) and focus terminal |
| | `⇧⌘I` | [Import terminal output](#importing-terminal-output) |
| **Search** | `⇧⌘P` | [Search every memo and command](#searching-memos-and-commands) |
| | `⌘Y` | Search the [send history](#sending-text-again) |
| **Editing** | `⌘L` / click `[ ]` | Toggle checklist item (`- [ ]` ↔ `- [x]`) |
| | `⇧⌘L` | Move [completed items](#tidying-completed-items) to the end of their list |
| | `⌘B` / `⌘I` | Add or remove bold / italic |
| | `⇧⌘X` / `⌥⌘C` | Add or remove strikethrough / code |
| | `⌥↑` / `⌥↓` | Move lines up / down |
| | `⇧⌥↑` / `⇧⌥↓` | Duplicate lines above / below |
| | `⌘V` a URL onto selected text | Turn the text into a link (`[text](URL)`) |
| | `⌘E` | Switch between edit mode and view mode |
| | `Tab` / `⇧Tab` | Indent / unindent lines (in view mode, select the next / previous checkbox) |
| | `Space` / `⌘L` in view mode | Toggle the selected checkbox |
| | `⌘F` / `⌘G` | Find / Find next |
| | `⌘⇧C` / `⌘K` | Copy all / Clear current page (undoable with `⌘Z`) |
| **Sub-Pages & Tags** | `⌘T` / `⌘⇧W` | Add sub-page (up to 5 per tab) / Close current sub-page |
| | `⇧⌘T` | Restore a deleted memo or page |
| | `⌘⇧[` / `⌘⇧]` | Switch to previous / next sub-page |
| | `⌘1`–`⌘6` | Set color tag (Default, Blue, Green, Amber, Red, Purple) |
| **Window & Export** | `⌘M` | Collapse to mini-bar / expand |
| | `⌘[` / `⌘]` | Decrease / increase window opacity (`45%`–`100%`) |
| | `⌘P` | Toggle always-on-top floating mode |
| | `⇧⌘H` | Turn on Privacy Mode (turn it off from the menu bar) |
| | `⌘+` / `⌘-` / `⌘0` | Zoom font size in / out / reset |
| | `⌘S` / `⌘⇧S` | Save as Markdown… / Quick Export to folder |
| | `⇧⌘D` | Append to notes and clear |
| | `⌘/` | Show or close the shortcut list |
| | `⌘,` | Open Settings |
| | `⌘Q` | Quit QuickMemo (discards all memos unless saving is on) |

## Searching memos and commands

Press `⇧⌘P` in a memo to open the search window. **Search Memos and Commands…** in the memo's **⋯** menu opens it too.

| Key | Action |
| --- | --- |
| `↑` / `↓` | Select |
| `↩` | Open the memo / run the command |
| `⌘↩` | Paste the page into this tab's terminal without opening it |
| `⇧⌘↩` | The same, then submit |
| `Esc` / `⇧⌘P` | Close |

- **What is searched**: every page of the memos in all open tabs and of restored memos (`saved:`). Tab names match too. Separate words with spaces to find pages that contain all of them.
- **Commands**: run pinning, view mode, exports, templates, and more by name. Start with `>` to list only commands.
- **Restored memos** [move into the current tab](saving.md#saving-on-your-mac) when you open them.
- **Memos that are not saved** are included, because results are only shown on screen. `!m --find` does not find them.

## Sending text again

While [saving memos](saving.md#saving-on-your-mac) is on, QuickMemo keeps a history of the text you send to a terminal. Press `⌘Y` in a memo to list it, newest first, and type to search the text and tab names.

| Key | Action |
| --- | --- |
| `↩` | Insert at the cursor |
| `⌘↩` | Paste into this tab's terminal |
| `⇧⌘↩` | The same, then submit |

- Searching with `⇧⌘P` also lists matching history below memos and commands.
- Sending the same text again moves it to the top instead of adding a copy. The newest 500 items are kept.
- See [Send history](saving.md#send-history) for how long it is kept and what is left out.

## Importing terminal output

Press `⇧⌘I` in a memo to insert the text shown in its tab as a code block at the cursor. **Import Terminal Output** in the memo's **⋯** menu does the same. `⌘Z` undoes it.

| Terminal | What is imported |
| --- | --- |
| Ghostty | The selection, or the last 50 lines if nothing is selected |
| WezTerm, Terminal.app, [tmux](terminals.md#inside-tmux) | The last 50 lines |
| iTerm2, Orca | The text on screen, up to 50 lines |
| Warp and others | Not supported. Copy in the terminal and paste into the memo with `⌘V` |

- **In Ghostty, the clipboard is used while importing** and put back afterwards. The restored contents can be pasted only on this Mac, not on your iPhone or other devices. If the contents could not be put back, nothing is imported. A clipboard history app may record the location of a temporary file.
- **Tested**: in Ghostty 1.4.0, importing a selection and the last 50 lines, and restoring the clipboard. In WezTerm, only reading with `wezterm cli get-text`. Terminal.app, iTerm2, and Orca have not been tested yet.
- Imported text is part of the memo: it is saved if saving is on, and a [secret](saving.md#when-a-secret-is-found) in it stops the memo from being saved.
- If you switch tabs or pages while importing, it is canceled so that nothing is written to another memo.

## Adding files and images

Drag files or folders from Finder into a memo in edit mode to insert paths your AI CLI can read, right where you drop them. Copying them in Finder and pressing `⌘V` does the same. `⌘Z` undoes it.

| What you add | What is inserted |
| --- | --- |
| A file inside the tab's working folder | `@src/main.swift` (`@"My Files/a.txt"` if there are spaces, `@src/` for a folder) |
| A file anywhere else | An absolute path that also works in a shell (`/Users/me/My\ Files/a.txt`) |
| A copied image, such as a screenshot | The path to a PNG file saved in a temporary folder |

- **Working folder**: the folder of the program now running in the memo's tab, so it follows `cd`. In Orca, it is where you ran `!m`.
- **When paths are absolute**: the working folder is unknown in tabs connected with SSH, in Warp, and in tabs QuickMemo has not been able to check yet.
- **Pasting a path as text**: if the text is only the path of an existing file inside the working folder, it changes to the `@` form. `⌘Z` brings the path back. Paths in code are left as they are.
- **Where images are kept**: in a temporary folder only you can read (`$TMPDIR/QuickMemo`). Images older than 7 days are deleted the next time QuickMemo starts or saves an image. **Deleting a memo does not delete its images right away.** If an app copies both text and a picture, such as a spreadsheet, the text is pasted.
- **Finder**: memos now stay visible when you switch to Finder, so that you can drag from it.

## Sending instructions one at a time

Write instructions for the AI as a checklist, then press `⌥⌘↩` to send and run them one by one from the top.

```markdown
- [ ] Add tests for the login screen
  - Cover the error message too
- [ ] Update the steps in the README
```

- **What is sent**: the first unfinished item on the page and the details indented under it, without `- [ ]`. Indented checkboxes are separate instructions and are sent later. Checkboxes in quotes and code are ignored.
- **After sending**: an item that reached the original tab is checked off automatically (`⌘Z` undoes it). The cursor stays in the memo, so press `⌥⌘↩` again for the next item.
- **When it is not checked off**: if the text was copied to the clipboard because it could not be sent, or if you chose **Paste Only** in the confirmation.
- **If Enter inserts a newline in your AI CLI**: in Ghostty and tmux, QuickMemo follows the key settings of your AI CLI. In other terminals, the item is checked off even though the text stays in the input box. See [How sending works](terminals.md#how-sending-works).

## Sending the same text to several tabs

Tell every AI you are running about a change of plan or a shared constraint at once. To send only part of the memo, select it first.

1. Choose **Send to Several Tabs…** in the memo's **⋯** menu, or find it with `⇧⌘P`.
2. Choose the tabs. None is selected at first.
3. Press **Paste Only** or **Send and Run**. The `Return` key means **Paste Only**.

- **Tabs you can choose**: those where you have opened a memo and that can be [reached directly](terminals.md#how-sending-works). Terminal.app and Warp tabs are not listed.
- **Your screen**: the terminal does not come to the front, and the tab you are looking at stays. Only Ghostty switches tabs for a moment while sending.
- **Tabs that did not receive the text** are listed by name. Nothing is copied to the clipboard.
- **Confirmation**: as with `⇧⌘↩`, **Send and Run** asks first about [commands that are hard to undo, secrets](terminals.md#how-sending-works), and tabs that look like production.

## Letting the AI read your memo

Ask Claude Code to "look at my memo", and it reads the memo of the tab it is in. You can hand over a long memo or several pages without sending them with `⌘↩`. Install the skill once:

```bash
mkdir -p ~/.claude/skills/quickmemo
curl -fsSL https://raw.githubusercontent.com/HR0101/QuickMemo/main/skills/quickmemo/SKILL.md \
  -o ~/.claude/skills/quickmemo/SKILL.md
```

Claude Code may ask for permission to run the skill the first time. In other AI CLIs, ask the AI to run `quick-memo --for-ai`.

- **Which memo**: only the one for the AI's own tab. If QuickMemo cannot tell which tab that is, it hands over nothing instead of using another tab's memo. This does not work in Warp, or in versions of Ghostty that do not report a tab's TTY.
- **What is left out**: everything while Privacy Mode is on. For a page with a [secret](saving.md#when-a-secret-is-found), the AI is told only that the page exists.
- **Read only**: if QuickMemo is not running, the command says so and does not start it.
- **Where it goes**: what the AI reads becomes part of the conversation, which is sent to the AI service.

### Memos the AI should not see

Choose **Hide This Memo from AI** in the memo's **⋯** menu. Choose it again to undo it.

- **What it blocks**: `--for-ai`, `--print`, `--copy`, `--export`, `--done`, `--find`, and `--save-template` no longer hand over the text, even when you run them yourself. Everything in the memo window, including `⌘↩`, still works.
- **How long it lasts**: clearing the memo or restoring a saved one keeps it. Moving a page into another memo hides that memo too. If saving is off, it lasts until QuickMemo quits.
- **To undo it**, use the **⋯** menu. There is no command, because the AI could run it.

> **This blocks only QuickMemo's own commands.** An AI that can read files on your Mac can still read saved memos, copies in iCloud Drive, and notes you appended to. For anything it must not see, use `!m --no-save`. [Encryption](saving.md#encrypting-the-saved-files) protects only the memos saved on your Mac.

## Seeing how far each AI is

With hooks in your AI CLI, the memo list shows whether the AI in a background tab is working or finished.

| Shown | Meaning |
| --- | --- |
| `2 left` | Some checklist items have not been sent |
| `In flight 3 min, 2 left` | The AI is working |
| `Done 5 min ago` | The AI has finished and no items are left |

This appears in **Tab Memos** in the menu bar, in **Send to Several Tabs…**, and in `quick-memo --list`. If items are left when the AI finishes, it goes back to `2 left`.

Add this to `~/.claude/settings.json` for Claude Code, or `~/.codex/hooks.json` for Codex CLI. If you already have `hooks`, add to them. Codex CLI asks you to trust the hooks first.

```json
{
  "hooks": {
    "UserPromptSubmit": [{ "hooks": [{ "type": "command", "command": "quick-memo --agent running || true" }] }],
    "Stop": [{ "hooks": [{ "type": "command", "command": "quick-memo --agent done || true" }] }],
    "Interrupt": [{ "hooks": [{ "type": "command", "command": "quick-memo --agent done || true" }] }],
    "SessionEnd": [{ "hooks": [{ "type": "command", "command": "quick-memo --agent idle || true" }] }]
  }
}
```
- **`|| true`** keeps a problem in QuickMemo from stopping the AI. If QuickMemo is not running, nothing happens.
- **What is passed**: only the state of the tab. Your instructions and the AI's answers are not read. It stays on your Mac and uses no network.
- **`Interrupt`** is for stopping with `Esc`. Claude Code needs version 2.1.335 or later.
- **Tabs shown**: those where you have opened a memo. Warp, and versions of Ghostty that do not report a tab's TTY, are not shown, because QuickMemo cannot tell which tab the AI is in.
- **Storage**: nothing is saved on your Mac. After QuickMemo restarts, the state appears with the next notification.

## Seeing what changed in Git after you sent

When you send text to the terminal, QuickMemo records the branch, the commit, and the number of changed files. If any of them is different when the memo is shown later, one line at the bottom of the memo says so.

```text
At send: feat/auth @ a1b2c3d → Now: +4 files
```

- **When it checks**: when you switch to the tab and its memo appears, and when you click the memo. If the tab is now working in another repository, the line shows its name and branch.
- **When nothing is shown**: without a change, outside a Git repository, or when the [working folder](#adding-files-and-images) is unknown. The **x** at the right hides the line until you send again.
- **The number of files** is the number of entries in `git status`. If the number is the same, changes to other files are not shown. If the repository's own `.git/config` defines a filter, files are not counted, so that its command does not run.
- **Folders that are not checked**: repositories in Documents, Desktop, Downloads, Library, Pictures, Music, Movies, or on external disks, because macOS may ask for permission.
- **Where it is stored**: the record is part of the memo. If you [save memos on your Mac](saving.md#saving-on-your-mac), it is saved with them, including the location of the repository and the branch name.
- **Turning it off**: turn off **Settings… > General > Show Git Changes Since You Sent**. This also deletes the records.

## Edit mode and view mode

Switch with `⌘E` or **View Mode** in the memo's **⋯** menu. Each memo remembers its mode, and new memos open in edit mode.

- **Edit mode**: edit the Markdown directly. Headings, bold, italic, strikethrough, links, code, quotes, and code blocks are highlighted. `Return` continues a list, and `Tab` / `⇧Tab` indent it. Typing with an input method, such as for Japanese, is not interrupted.
  - Bold and the other marks apply to the selected text. With nothing selected, an empty pair is inserted around the cursor. With several lines selected, each line is marked after its list or heading marks.
  - A URL pasted onto text in code or in an existing link replaces the text instead of making a link.
- **View mode**: hides markers such as `#` and `**` and formats headings, lists, quotes, code, tables, and links. You can't edit text, but you can still toggle checkboxes: click one, or select it with `Tab` / `⇧Tab` and press `Space` or `⌘L` (`⌘Z` undoes it).
  - Each code block has its language (such as `bash`, written after the opening fence) and a copy button at the top right. Only the code is copied. The last line break is left out, so a one-line command pasted into a terminal waits until you press `Enter`.
- **Sending and copying**: with nothing selected, both modes use the original Markdown. Text selected in view mode is used as displayed, without markers.
- **Links and images**: only `http`, `https`, and `mailto` links can be opened. Images are not loaded; their description is shown as a link.

## Tidying completed items

**Completed Items** in the memo's **⋯** menu tidies every checklist on the page. It works in both modes, and one `⌘Z` undoes it.

- **Move to End** (`⇧⌘L`) moves completed items to the end of their own list. Lists separated by a blank line, a heading, or text are sorted separately.
- **Delete** removes completed items.
- **Indented details and sub-items** stay with their parent. An item with unfinished sub-items does not count as completed, even if the item itself is checked.

## Moving, merging, and splitting pages

These are in the memo's **⋯** menu. They wait while you are composing text with an input method or while a checklist instruction is being sent.

- **Move Selection to New Page** cuts the selected text into a new page. It works in edit mode, and is also in the right-click menu. `⌘Z` on the original page brings the text back there.
- **Move Left** and **Move Right** change the order of the pages.
- **Append to the Previous Page** adds the current page to the end of the previous one, after a blank line. If you undo it with `⌘Z`, press `⇧⌘T` to bring the page back.
- **Move to Another Tab's Memo** moves the page with its undo history and keeps this tab's memo open. If the other memo already has 5 pages, the text is added to its last page. Moving a page out of a `--no-save` memo stops the other memo from being saved, too.

## Naming a tab

Choose **Rename This Tab…** in the memo's **⋯** menu, or run `!m --name review`. The name stays even when the terminal changes its own tab title.

- **Where it is used**: the top left of the memo, the memo list, `!m --find`, the file name and heading of exports, headings in your notes, and the file name and heading of copies in iCloud Drive. The tab in your terminal is not renamed.
- **How long it lasts**: it stays after you clear the memo. If [saving](saving.md#saving-on-your-mac) is on, it also survives a restart of QuickMemo. Otherwise it lasts until QuickMemo quits.

## Pages, colors, and display

- **Pages**: up to 5 per tab, each with its own undo history. Point at a page number to see its first line and number of lines. If memos are excluded from screen sharing, only the number of lines is shown.
- **Themes**: choose Standard, Sticky Note, Whiteboard, Blackboard, Dot Grid, Index Card, Blueprint, or Terminal on the Display tab of Settings. The theme applies to every memo.
  - In Dark Mode, Sticky Note, Dot Grid, and Index Card use dark paper, and Whiteboard becomes Blackboard. Blackboard, Blueprint, and Terminal are always dark.
  - Code uses a monospaced font in every theme.
- **Colors**: Default, Blue, Green, Amber, Red, and Purple. Use `⌘1`–`⌘6` or `--color`. The color changes the paper in Sticky Note, and the line and headings in the other themes (only the line in Standard).
- **Buttons at the top right**: a send button and a **⋯** menu with everything else. Choose **Choose Buttons…** in that menu to open the settings, where you can pick which buttons to show, or show them only while pointing at the memo.
- **Mini-bar**: `⌘M` collapses the memo to its header.
- **Opacity**: `⌘[` / `⌘]`, from 45% to 100%.
- **Size**: the window size and the font size (`⌘+` / `⌘-`) are remembered, for memos you create later and the next time QuickMemo starts.
- **Appearance and language**: light or dark, and English or Japanese, follow macOS. To fix the language, set the environment variable `QUICK_MEMO_LANG=en|ja`.

## Templates

Save prompts you reuse, then insert them with `!m --template <name>` or from **This Memo > Templates** in the menu bar.

Templates are Markdown files in `~/Library/Application Support/QuickMemo/Templates`. They are kept regardless of the saving setting, and you can edit or delete them in any editor.

### Template variables

These are replaced with current information when you insert the template.

| Variable | Replaced with |
| --- | --- |
| `{{cwd}}` | The working folder |
| `{{branch}}` | The Git branch |
| `{{git_status}}` | The changed files (`git status --short`, up to 50) |
| `{{git_diff_stat}}` | The amount of change since the last commit (`git diff --stat HEAD`, without new files you have not added yet) |
| `{{clipboard}}` | The text on the clipboard, up to 20,000 characters |
| `{{date}}` / `{{time}}` | The date (`2026-01-31`) / the time (`09:05`) |
| `$CURSOR` (or `{{cursor}}`) | Where to put the cursor after inserting (the first one only) |

```markdown
Review the changes on {{branch}}. Look closely at: $CURSOR

{{git_diff_stat}}
```

- **Working folder**: the folder where you ran the command for `!m --template`, or the [working folder](#adding-files-and-images) of the memo's tab when you use the menu.
- **When there is nothing to show**, the reason is written instead, such as "(not a Git repository)", "(no changes)", or "(unknown folder)". It is never an error.
- **Left as they are**: names not in the table, such as `{{name}}`, and any `{{…}}` in the clipboard or in text you add after the command.
- QuickMemo only reads from Git. It never writes to your repository.

## Checking the settings

You can check what you chose in the settings window from a terminal, even while QuickMemo is not running.

```bash
quick-memo config            # Shows every setting (--json for JSON)
quick-memo config validate   # Finds values that cannot be used and missing folders
quick-memo config export > quickmemo-settings.plist   # Exports only the settings you changed
```

- **Nothing is changed.** `config validate` exits with 1 if there is a problem.
- **To move them to another Mac**, quit QuickMemo there and run `defaults import io.github.hr0101.quickmemo quickmemo-settings.plist`. Memos, templates, and the encryption key are not included. The exported file contains folder paths.
- **Open at Login** is managed by macOS, so it is not shown.
- If you run `!m config` in an AI CLI, the AI also sees the folder paths.
- To write just the word "config" in a memo, use `m -- config`.

## Using QuickMemo from other tools

`--status` and `--json` only read memos. They never start QuickMemo when it is not running, so a status bar can call them repeatedly.

| Command | Output |
| --- | --- |
| `quick-memo --status` | `2 open, 3 done`, `Memo` if there are no checklist items, or nothing without a memo |
| `quick-memo --status --json` | The current tab in `tab`, or `null` without a memo |
| `quick-memo --print --json` | The same, plus the text of each page in `pages`. A [memo hidden from AI](#memos-the-ai-should-not-see) has `isHiddenFromAI` instead of `pages` |
| `quick-memo --list --json` | Every tab with a memo in `tabs`, without the text |
| `quick-memo --find "word" --json` | Matching memos in `results` |
| `quick-memo --templates --json` | Template names in `templates` |

```json
{"isRunning":true,"schemaVersion":1,"tab":{"activePage":1,"characterCount":42,"color":"blue","completedTaskCount":3,"id":"ghostty:…","isActive":true,"isCollapsed":false,"isOpen":true,"isPinned":true,"name":"api","openTaskCount":2,"pageCount":1,"stage":"inFlight","stageSince":"2026-12-30T01:20:00Z","updatedAt":"2026-12-30T01:23:45Z"}}
```

- **When QuickMemo is not running**: `isRunning` is `false`, `tab` is `null`, and `tabs` is empty. The exit status is 0.
- **Errors**: `{"error":{"message":"…"},"schemaVersion":1}` goes to standard output, with a nonzero exit status.
- **Compatibility**: `schemaVersion` changes only when a field is removed or its meaning changes. New fields may be added.
- Checklist items inside code blocks are not counted.
- **Progress**: `stage` is `staged` (items not sent yet), `inFlight` (the [AI is working](#seeing-how-far-each-ai-is)), or `done`. It is left out when none applies. While the AI is working, `--status` starts with `in flight`.

In Starship (`~/.config/starship.toml`), this shows the counts for the tab with the prompt.

```toml
[custom.quickmemo]
command = "quick-memo --status"
when = true
format = "[$output]($style) "
```

For anything that runs outside a tab, such as the tmux status bar, use `--tab active` to get the last used tab.

```tmux
set -g status-right '#(quick-memo --status --tab active)'
```

In Raycast or Alfred scripts, you can pick values from the list with a tool such as [jq](https://jqlang.org/).

```bash
quick-memo --list --json | jq -r '.tabs[] | "\(.name): \(.openTaskCount)"'
```
