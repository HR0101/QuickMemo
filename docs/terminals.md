# Supported terminals

[English](terminals.md) · [日本語](terminals.ja.md) · [Back to README](../README.md)

| Terminal | How the tab is identified | Follows tab switches | Send to Terminal (`⌘↩` / `⇧⌘↩`) | Permission | Tested on a real app |
| --- | --- | --- | --- | --- | --- |
| **Ghostty** | Tab ID looked up by TTY (front tab on versions that do not expose the TTY) | Yes | Direct, to the originating tab | Automation | 1.4.0: lookup and sending |
| **WezTerm** | Pane ID (`WEZTERM_PANE`) | Yes (`wezterm cli`) | Direct, to the originating pane | None | 20240203: tracking and sending |
| **Orca** | Tab ID (`ORCA_PANE_KEY`) | Yes (`orca` CLI) | Direct, to the originating terminal | None | 1.4.261: tracking and sending |
| **iTerm2** | Session ID | Yes | Direct, to the originating session | Automation | 3.7.11: tracking and sending |
| **Terminal.app** | TTY | Yes | Copies to clipboard and focuses the app | Automation | macOS 26: window following and copying |
| **Warp** | Tabs cannot be identified; one memo is shared by the whole app | Per app | Copies to clipboard and focuses the app | None | Not yet |
| **tmux** (in any terminal, listed here or not) | Pane ID (`TMUX_PANE`) | Yes (windows and panes) | Direct, to the originating pane | None | 3.6b: tracking and sending through its commands, not yet in a terminal window |
| **Others** | TTY | No (hidden when you switch apps; run `!m` to show it again) | Copies to clipboard | None | Not yet |

**If the memo's tab is not available, nothing is sent to another tab.** When that tab was closed, the terminal does not respond, or permission is missing, the text is copied to the clipboard and "Copied" is shown instead.

- **Splits**: Ghostty and Orca share one memo per tab, and Ghostty sends to the focused pane of that tab. iTerm2 and WezTerm keep a separate memo per pane.
- **Terminal.app and other TTY-based terminals**: macOS can reuse a TTY after its tab closes, so a new tab may show the memo of a closed one. Clear memos you no longer need with `!m -c`.
- **AI CLIs**: `!m` was tested on Codex CLI 0.180.0 and Antigravity CLI 1.6.4 in addition to Claude Code. Gemini CLI has not been tested.
- **tmux**: each pane has its own memo. See [Inside tmux](#inside-tmux).
- **Older Ghostty versions**: the originating tab cannot be determined in versions that do not expose the TTY. The memo then belongs to whichever tab is in front when `!m` runs, and is sent to that tab.

## How sending works

- **`⌘↩`** pastes into the input box of the original tab, so you can adjust it, for example by adding an `@file`, before you submit.
- **`⇧⌘↩`** pastes and presses the submit key, which is usually Enter.
- **If you changed the submit key**: in Ghostty and tmux, QuickMemo reads the key settings of Claude Code, Codex CLI, and Antigravity CLI. If you have remapped Enter to insert a newline, it presses the key you use to submit, such as `⌃Enter`. This applies to `⇧⌘↩` and `⌥⌘↩`.
  - It reads `~/.claude/keybindings.json`, `~/.codex/config.toml`, and `~/.gemini/antigravity-cli/keybindings.json`. It only looks up the submit key; nothing from these files is saved or sent anywhere. If a file is somewhere else or cannot be read, it presses Enter. For Claude Code only, you can fix the key to Enter or `⌃Enter` with **Submit Key for Claude Code** under **Settings > General**.
  - Tabs running anything else, such as a shell, always get Enter, and so do SSH sessions and other terminals. If Enter inserts a newline in your AI CLI there, the text is not submitted; press your own submit key.
  - If you submit with `⌃Enter` in Codex CLI, a command that starts with `/`, such as `/status`, opens the list of suggestions and does not run. Press Enter after it is pasted.
- **Confirmation**: `⇧⌘↩` asks first when the text contains a command such as `rm -rf`, `sudo`, `| sh`, `git push --force`, `terraform destroy`, or `kubectl delete`, when it contains [a secret](saving.md#when-a-secret-is-found), or when the tab looks like a root, SSH, or production session. You can choose to paste without running. It looks for common patterns and does not catch everything. `⌘↩` pastes without asking, and the top right of the memo tells you if the text contains a secret. Turn it off under **Settings > General**.
- **Invisible characters**: control characters such as ESC, bidirectional overrides, zero-width spaces, and runs of variation selectors are removed before sending. Kanji variants such as “葛󠄀” and emoji are sent as they are. The number removed is shown at the top right of the memo, and the memo itself is not changed.
- **Multiple lines**: Multi-line prompts are pasted as one block through Ghostty's `input text`, WezTerm's `wezterm cli send-text`, `orca terminal send`, or iTerm2's `write text` with bracketed paste. In Orca and iTerm2, a shell without bracketed paste support, such as the bash 3.2 bundled with macOS, still runs each line as it arrives, with stray characters such as `00~` added.

## Inside tmux

Running `!m` inside tmux opens the memo of that pane. There is nothing to set up.

- **Following**: the memo changes when you switch windows or panes. QuickMemo does not change your tmux settings or add hooks. It asks tmux every 0.5 seconds, only while tmux is in front and a memo is open.
- **Sending**: a single line goes through `tmux send-keys -l`, and several lines or long text through `tmux paste-buffer -p`. If you are looking at past output (copy mode), that is closed first. Text you copied in tmux is kept. With `synchronize-panes` on, single lines and Enter reach the other panes too.
- **Closing the terminal**: the memo stays with its pane as long as the tmux server runs. When the server exits, the memo is detached from the pane.
- **Orca, Warp, Alacritty, and others**: some terminals do not tell other apps which TTY a tab uses. There, QuickMemo remembers the tab where you ran `!m`, or the whole app if tabs cannot be identified, as the one showing tmux. Run `!m` outside tmux to undo this.
- **Not covered**: tmux on a machine you reached over SSH is treated as the tab of the outer terminal. tmux 3.2 or later is required.

## Permissions

- **Automation** is needed for Ghostty, iTerm2, and Terminal.app to tell tabs apart, send text, and [import output](usage.md#importing-terminal-output). QuickMemo reads the text shown in a terminal only when you import it. The first time, macOS shows a message such as *"QuickMemo" wants access to control "Ghostty"*. Choose **Allow**. If you denied it, turn it on under **System Settings → Privacy & Security → Automation → QuickMemo**. While permission is missing, QuickMemo in the menu bar shows "⚠️ Not Allowed to Control …", which explains how to fix it. If QuickMemo is not listed or that does not help, export the memos you need, quit QuickMemo, run `tccutil reset AppleEvents io.github.hr0101.quickmemo`, and open it again.
- **Accessibility and Input Monitoring** are not required. macOS may ask for access to a folder, depending on where you save or append memos. The global shortcut uses Carbon's `RegisterEventHotKey`, and the CLI talks to the app over a Unix domain socket that only you can access (`/tmp/quick-memo-$UID/ipc.sock`). Both ends refuse a connection from another macOS user.

## Checking your setup

When something does not work, run this in the terminal you use. It also says how to fix any problem it finds.

```bash
quick-memo doctor          # m doctor does the same
quick-memo doctor --copy   # Also copies the result, for an issue report
```

| Checked | Details |
| --- | --- |
| Versions and signature | Whether the CLI, the app, and the running app match. The kind of signature and the quarantine attribute |
| Connection and files | Whether the running QuickMemo answers, and whether only you can read its socket and saved memos |
| Terminal | The detected terminal and tab ID, and Automation permission for Ghostty, iTerm2, and Terminal.app if they are running |

- **It only checks.** It does not change settings or files, start QuickMemo, or ask for permission.
- **`--copy`** leaves out file paths, your user name, and tab IDs. Read the result before you paste it anywhere.
- If you run `!m doctor` in an AI CLI, the AI also sees the paths and the tab ID. Use a normal shell if you do not want that.
- To write just the word "doctor" in a memo, use `m -- doctor`.

## Troubleshooting

- **`!m` doesn't open a memo**: if the AI is working, use `⌃⌥M` instead ([details](usage.md#opening-a-memo-while-the-ai-is-working)). Memos also stay hidden while Privacy Mode is on.
- **You are not sure why**: run [`m doctor`](#checking-your-setup).
- **The memo doesn't change when you switch tabs**: check the Automation permission above. You may need to allow it again after an upgrade.
- **"Pasted, not submitted" is shown**: the text is in the input box, but the submit key could not be pressed. Sending again would add it twice, so press your submit key (usually Enter) there instead. This applies to tmux and WezTerm.
- **The menu bar says "Commands Are Unavailable"**: `m` does not work in terminals right now. The item shows the reason; choose it to try again.
- **"Copied" is shown when sending**: the original tab could not be reached, so the text was copied. "Not allowed. Copied" means that Automation permission is missing. Go to the tab you want and press `⌘V`. The text is marked so that clipboard managers can skip it, though not every app honors the mark. If it contains a secret such as an API key, it is removed after 30 seconds.
