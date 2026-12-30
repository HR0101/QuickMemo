# Saving memos

[English](saving.md) · [日本語](saving.ja.md) · [Back to README](../README.md)

## When memos disappear

By default, memos exist only in memory and are never written to a file.

| What you do | The memo |
| --- | --- |
| Close it with `Esc`, or switch tabs | Stays |
| Close the terminal tab | Stays ([you can change this](#when-a-tab-closes)) |
| Quit the terminal | Stays (`!m --restore` moves it to another tab) |
| Clear a page with `⌘K` | Only that page is cleared (`⌘Z` undoes it) |
| `!m -c` / `!m -c -a` | This tab's memo / every memo is cleared ([can be restored](#bringing-back-a-deleted-memo)) |
| Quit QuickMemo, or restart your Mac | All memos are gone, unless saving is on |

Text you send with `⌘↩` may stay in the history of the AI CLI that received it. Clearing the memo does not remove it there.

## Bringing back a deleted memo

`⇧⌘T` or `!m --undelete` brings the last deleted memo back into the current tab. Do it again to bring back the one before it. **Restore Deleted Memo to Current Tab**, in **Tab Memos** in the menu bar, lets you choose from the last 10.

- **What can come back**: memos and pages removed by clearing or closing a page, `!m -c`, `!m -c -a`, or **Delete the Memo** when a tab closes. Only pages with text are kept. Memos appended to your notes are not included.
- **Where it goes**: an empty page is filled; otherwise pages are added at the end. Existing text is never replaced.
- **How long it is kept**: in memory only, never in a file, until QuickMemo quits. Memos marked "Don't Save" can be brought back too.

## Saving on your Mac

Open **Settings… > Saving** from the menu bar. Under **Save Memos**, choose 1 day, 7 days, 30 days, or forever.

- **After QuickMemo restarts**: Memos return to their tabs as long as the terminal app kept running. They start hidden, so run `!m` in a tab to show its memo.
- **After the terminal quits**: Even when saving is off, memos remain as long as QuickMemo keeps running. Tab IDs can be reused by unrelated tabs, so memos are kept separately instead of being attached to a guessed tab. Pick one from **Tab Memos** in the menu bar, or run `!m --restore`, to move it into the current tab.
- **Searching**: `!m --find` covers titles and text. Memos that are not saved are never searched.
- **Deleting**: Clearing a memo also removes it from the saved file, except for [the name you gave the tab](usage.md#naming-a-tab) and the [send history](#send-history). Choosing **Do Not Save** deletes the saved file and the send history, after asking you.
- **Expiry**: The period starts when you last opened or edited a memo. After that, the memo is removed from the saved file. A memo on screen is kept even if you have not edited it.

### If a saved file cannot be read

QuickMemo never replaces a file it could not read with an empty one.

- **If it is damaged**: it is kept under a name like `memos.corrupt.json`, and saving continues in a new file. Earlier copies are never overwritten. The warning in the menu bar and the Saving tab of Settings show where it is.
- **If it cannot be opened, or a newer version saved it**: the file is left alone, and saving on this Mac stops. Fix the cause, then press **Try Again** on the Saving tab of Settings.
- **If only the send history cannot be opened**: memos work as usual. The history is not saved until it can be opened.

> **Memos are saved without encryption by default** ([you can turn it on](#encrypting-the-saved-files)). They are in `~/Library/Application Support/QuickMemo/memos.json`, readable only by your macOS account and excluded from Time Machine. For memos containing API keys or other secrets, use `!m --no-save` or **Don't Save This Memo**. This lasts until QuickMemo quits, so set it again after a restart.

### Encrypting the saved files

Turn on **Encrypt Saved Memos and Send History** under **Settings > Saving** to encrypt `memos.json` and `history.jsonl` with AES-256-GCM. It is off by default. Files already saved are rewritten right away.

- **The key** is random and kept in the login keychain of this Mac. It is not synced with iCloud Keychain, and there is no password to choose.
- **After an update**, macOS asks at the next launch whether QuickMemo may use the keychain. Enter your login keychain password and choose **Always Allow**, and it will not ask again until the next update. This happens because QuickMemo is not signed with a Developer ID.
- **If you do not allow it**, the saved files are left untouched and nothing is saved on this Mac. **Try Again** under **Settings > Saving** opens them. Memos you wrote in the meantime are kept as well, but they are lost if you quit QuickMemo first.
- **If the key is lost** from the keychain, nobody can open the saved memos. Choosing **Do Not Save** deletes the files so that you can start over.
- **Turning it off** rewrites the files without encryption and deletes the key. Do this before going back to an older version that does not support encryption. Homebrew's `--zap` does not delete the key, so turn encryption off before uninstalling if you do not want to leave it behind.

> **Only these two files are encrypted.** Copies in iCloud Drive, memos appended to notes, [recorded constraints and dead-ends](#keeping-constraints-and-dead-ends), templates, exported files, and pasted images are not. While QuickMemo is running, the text of your memos is in memory. Use FileVault as well to protect the whole Mac.

### When there are more than 5 pages

A tab holds up to 5 pages, not counting blank ones. When a memo doesn't fit, choose one of these. Neither loses any text.

- **Append to the Last Page** (`--restore --merge`) adds the pages that don't fit to the end of page 5, separated by blank lines.
- **Move only the pages that fit** (`--restore --keep-rest`) leaves the rest in the restored memo, so you can move them to another tab. If the tab has no room, nothing is moved.

When you pick a memo from **Tab Memos**, QuickMemo asks which one you want. `!m --restore` on its own moves nothing and tells you the options.

## Send history

While saving memos is on, text you send to a terminal is kept for the same period. [Press `⌘Y` to find it and send it again](usage.md#sending-text-again).

- **What is left out**: text sent from a memo marked **Don't Save This Memo** (`--no-save`), or to that memo's tab. Text containing a [secret](#when-a-secret-is-found) is left out even if you allowed its memo to be saved.
- **If you mark a memo `--no-save` later**, the text sent from it is removed from the history too.
- **Clearing a memo does not clear the history.** Use **Settings > Saving > Send History > Delete All…**. Choosing **Do Not Save** for memos deletes it too.
- It is not copied to iCloud Drive, and `!m --find` does not search it.

> **The history is not encrypted by default either** ([it can be, together with memos](#encrypting-the-saved-files)). It is stored in `~/Library/Application Support/QuickMemo/history.jsonl` (one JSON object per line), readable only by your macOS account and excluded from Time Machine.

## When a secret is found

A memo that contains an API key or a private key is automatically kept from being saved. A shield appears at the top right of the memo; click it to see why.

- **What stops**: saving on your Mac, copying to iCloud Drive, `!m --find`, appending to notes, and the [send history](#send-history). Copies already saved on your Mac or in iCloud Drive are removed. The memo stays on screen and is gone when QuickMemo quits.
- **What is found**: keys in a known format, such as PEM private keys, JWTs, and keys for AWS, GitHub, GitLab, Slack, Google, Stripe, npm, PyPI, Docker, SendGrid, DigitalOcean, Databricks, Shopify, Notion, Linear, Atlassian, Hugging Face, OpenAI, Anthropic, Groq, xAI, Replicate, and Perplexity. The check runs only on your Mac, and nothing is sent anywhere.
- **When you copy it**: if text copied with `⇧⌘C`, `!m -y`, or a code block's copy button contains a secret, QuickMemo asks clipboard history apps not to keep it and does not send it to your iPhone or other devices. Whether a history app honors this depends on the app.
- **To save it anyway**: click the shield and choose **Save This Memo Anyway**, or run `!m --allow-save`. Clearing the memo withdraws the permission.
- **Not affected**: memos that were saved before this feature was added, or before a new kind of key was recognized, stay saved. Files you export yourself with `⌘S` or `--export`, and templates, are not blocked.

> **This does not catch every secret.** Passwords and other text without a known format are not detected. Use `!m --no-save` for memos that must never be saved.

## Copying to iCloud Drive

Turn on **Also Copy to iCloud Drive** under **Settings > Saving** to write each memo as a Markdown file in the `QuickMemo` folder of iCloud Drive. You can read the files on an iPhone in the Files app. This is off by default, and works even when saving on your Mac is off.

- **It is one-way.** Edits made on an iPhone or another Mac do not change the memo. An edited file is not overwritten; it is kept with `(edited)` added to its name.
- **Clearing a memo deletes its file.** It may stay in iCloud's Recently Deleted for a while. Files you have edited are not deleted.
- **Files stay in these cases.** Delete the ones you don't need from **Open iCloud Folder**.
  - You quit QuickMemo while saving was off
  - The memo's saving period ended
  - You turned off copying to iCloud Drive
  - You uninstalled QuickMemo, even with `--zap`
- **Memos marked Don't Save This Memo (`--no-save`) are not copied.** Files already copied are deleted.
- Changes are copied after about 10 seconds.

> **QuickMemo does not encrypt these files**, even when **Encrypt Saved Memos and Send History** is on. Use `!m --no-save` for memos containing API keys or other secrets.

## When a tab closes

Choose what happens under **Settings > Saving > When a Terminal Tab Closes**.

| Setting | What happens |
| --- | --- |
| Keep the Memo (default) | It stays in **Tab Memos** until you quit QuickMemo |
| Delete the Memo | It is deleted. You can [bring it back](#bringing-back-a-deleted-memo) until QuickMemo quits |
| Append to Notes, Then Clear | It is written to your [note folder](#keeping-finished-memos-in-your-notes), then cleared |

- This works in Ghostty 1.4, WezTerm, iTerm2, and Terminal.app while QuickMemo is running, about 5 to 15 seconds after the tab closes. Orca and Warp are not supported, because QuickMemo cannot tell that a tab was closed.
- When the whole terminal quits, memos are always kept, so that a crash does not lose them.
- **Delete the Memo** also deletes memos marked `--no-save`. **Append to Notes** leaves those memos alone.

## Keeping finished memos in your notes

Choose a folder under **Settings > Saving > Notes Folder**. Then use **Done** in the memo's **⋯** menu, `⇧⌘D`, or `!m --done` to append all pages and clear the memo.

| Folder | Where memos go |
| --- | --- |
| Obsidian vault | Today's daily note, using the folder, date format, and template set in Obsidian |
| Any other folder | One file per day, such as `2026-12-27.md` |

- **A memo is cleared only after it has been written.** If the note cannot be written, the memo stays and the reason is shown.
- You can keep the note open in Obsidian. Text you were typing and the appended memo were both kept (tested with Obsidian 1.12.7).
- A memo that contains a [secret](#when-a-secret-is-found) is not appended even when you choose **Done**; the reason is shown.
- Memos marked **Don't Save This Memo** (`--no-save`) are never appended automatically. Quitting the terminal does not append anything either.
- Daily note formats with month or weekday names, and templates using Templater or other plugins, are not supported. For such templates, open today's note in Obsidian first; QuickMemo then appends to it.

> **Notes are not encrypted**, and a synced vault uploads them. Do not append memos containing API keys or other secrets.

### One note per repository

After you choose a folder, **Which Note** below it offers other ways to split your notes.

| Which Note | Where memos go, inside the folder you chose |
| --- | --- |
| One per Day (default) | As in the table above |
| One per Repository | `QuickMemo/<repository>.md`. Folders added with `git worktree` share the note |
| One per Worktree | `QuickMemo/<repository> - <folder>.md` for added folders, and `QuickMemo/<repository>.md` for the original one |

- **How the repository is found**: from the [working folder](usage.md#adding-files-and-images) of the memo's tab. Tabs outside a Git repository, and tabs whose folder is unknown (such as SSH sessions and Warp), use one note per day.
- **Repositories with the same name** share a note, even if they are in different places.
- **Add Tags and Branch** (off by default) adds `#quickmemo/<repository>` and the branch below the heading of each memo. New repository notes also start with properties (`repository`, `created`, and `tags`). Properties of existing notes are never changed.
- **Opening the note**: **Open the Note for This Memo** in the memo's **⋯** menu, or under **This Memo** in the menu bar, opens the note this tab's memo goes to. Notes in a vault open in Obsidian, others in the default app.

## Keeping constraints and dead-ends

Record what you decided while working with an AI, separately for each repository. After you start a new session, the AI is less likely to suggest the same rejected idea again.

Write lines like these in a memo. `Constraint:` is a rule to follow, and `Dead-End:` is an idea you rejected. The Japanese `制約:` and `却下案:` work too.

```markdown
Constraint: do not add external libraries
Dead-End: caching with Redis, because nobody can operate it
```

1. **Record**: choose **Record Constraints and Dead-Ends** in the memo's **⋯** menu. Only these lines are recorded. If text is selected, only the selection is used.
2. **Add them to an instruction**: choose **Constraints and Dead-Ends…** in the **⋯** menu, select the ones you need, and press **Add to Memo**. A summary of 2–3 lines is inserted at the cursor, so you can check it before sending with `⌘↩`.
3. **Export to notes**: **Export to Notes** in the same window adds them to `QuickMemo/<repository> - Decisions.md` in your notes folder, apart from the notes for memos. Lines already in the note are not added again.

- **Nothing is automatic.** Records are made and added to instructions only when you choose to.
- **How the summary is made**: no AI is used. The newest records that fit on one line are listed, followed by the number left out.
- **Which repository**: folders added with `git worktree` count as the same repository. Repositories with the same name in different places are separate. If you move a repository's folder, its earlier records are no longer shown.
- **Exported notes** are shared by repositories with the same name.
- **When nothing is recorded**: memos marked **Don't Save This Memo** are never recorded. If any of the lines contains a [secret](#when-a-secret-is-found), none of them is recorded and the reason is shown.

> **Records are not encrypted.** They stay in `~/Library/Application Support/QuickMemo/decisions.json` even when saving memos is off. Only your macOS account can read the file. Unlike memos, it is included in Time Machine backups, because records are meant to last. Delete the ones you no longer need with **Delete…** in **Constraints and Dead-Ends…**.

## Hiding memos while screen sharing

- **Privacy Mode** (`⇧⌘H`, the memo's **⋯** menu, or the menu bar): hides every memo at once and keeps them hidden, even when you switch tabs, run `!m`, or restart QuickMemo. Text added with `!m` is still stored. While it is on, the menu bar icon becomes a crossed-out eye; choose **Privacy Mode** there to turn it off.
- **Hide Memos When the Screen Locks or the Mac Sleeps** (under **Settings > General**, off by default): turns on Privacy Mode when you lock the screen, the Mac sleeps, or you switch to another macOS user, so memos do not appear if you come back and share your screen. Choose **Privacy Mode** in the menu bar to show them again.
- **Exclude Memos from Screen Sharing and Recording** (under **Settings > General**, off by default): memos stay on your own screen but do not appear in captures. Checked on macOS 26.7 with live ScreenCaptureKit capture; other versions and meeting apps have not been tested.

> The exclusion setting covers only the memo window. Menus and dialogs, including the tab names in **Tab Memos**, can still be captured. Use Privacy Mode when a memo must not be seen, and check with a test recording before you rely on the exclusion.
