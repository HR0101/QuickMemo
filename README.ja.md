<div align="center">

# QuickMemo

**ターミナル上の AI CLI（Claude Code / Codex CLI / Gemini CLI）作業に特化した、タブ・ウインドウ追従型の macOS ネイティブ一時メモツール**

[English](README.md) · [日本語](README.ja.md)

[![CI](https://github.com/HR0101/QuickMemo/actions/workflows/ci.yml/badge.svg)](https://github.com/HR0101/QuickMemo/actions/workflows/ci.yml)
[![Platform](https://img.shields.io/badge/platform-macOS%2013%2B%20(Universal)-0A84FF?style=flat)](https://github.com/HR0101/QuickMemo/releases)
[![Swift 6](https://img.shields.io/badge/Swift-6%20%C2%B7%20%E5%A4%96%E9%83%A8%E4%BE%9D%E5%AD%98%E3%82%BC%E3%83%AD-F05138?style=flat)](#インストール)
[![License: MIT](https://img.shields.io/badge/License-MIT-34C759?style=flat)](LICENSE)

[動作デモ](#動作デモ) · [タブ自動追従](#ターミナルのタブウインドウに自動追従) · [プロンプト送信](#下書きしたプロンプトを-ai-cli-へ直接送信) · [機能紹介](#シンプルなのに頼れるネイティブ機能) · [インストール](#インストール) · [コマンド・ショートカット](#使い方とショートカット)

<br />

<img src="docs/images/hero-workspace-ja.png" alt="Ghostty 上の Claude Code の横にフローティング表示された QuickMemo" width="92%" />

<sub><em>Claude Code・Codex CLI・Gemini CLI の入力欄で <code>!m --color blue</code> と打つだけ。ターミナルを止めずに即プロンプトへ戻り、そのタブ専用の一時メモが横に開きます。</em></sub>

</div>

---

## QuickMemo とは？

複数のターミナルタブや Worktree で AI CLI（**Claude Code** / **Codex CLI** / **Gemini CLI**）を並列稼働させていると、「このタブで直すべきチェック項目」や「長文プロンプトの下書き」をちょっと置いておく場所が欲しくなります。

QuickMemo は **ターミナルのタブごとに独立した一時フローティングメモ** を持ち、思考も作業も止めません：

- **AI CLI を止めない非ブロッキング起動**: `!memo` や `!m` を実行するとローカルソケット経由で即座にプロンプトへ戻るため、AI の応答待ちや作業を妨げません。
- **タブ・ウインドウ単位で自動切替**: タブを移動すると前のタブのメモを隠し、移動先タブのメモだけを元の位置・サイズで表示します（キーボードフォーカスも奪いません）。
- **別アプリでは自動で隠れる**: ブラウザやエディタへ移動すると自動で姿を消し、ターミナルに戻るとスッと再表示されます。
- **ワンキーで AI CLI へ直接投入 (`⌘↩` / `⇧⌘↩`)**: 横で練った複数行プロンプトを、元のタブの入力欄へ安全にそのまま貼り付け・送信できます。
- **アクセシビリティ権限・入力監視は不要**: Carbon `RegisterEventHotKey`（`⌃⌥M`）、Ghostty AppleScript、Orca CLI、`CGWindowListCopyWindowInfo` のみで動作します。

---

## 動作デモ

<div align="center">
  <img src="docs/images/demo-workflow-ja.gif" alt="QuickMemo 動作デモ: !m 起動、チェックリストクリック、タブ切替による自動追従、Cmd+Return 貼付、ミニバー折りたたみ" width="88%" />
</div>

1. AI CLI 内から `!m --color blue` で起動（非ブロッキングですぐターミナルへ復帰）。
2. `[ ]` をクリックまたは `⌘L` で即座にチェック切替（完了行には取り消し線）。
3. 別タブへ移動すると、タブごとのメモ・カラー・位置へ自動で切り替わります。
4. 下書きができたら `⌘↩`（そのまま送信するなら `⇧⌘↩`）で元の AI CLI へ直接貼り付け。
5. 画面を広く使いたい時は `⌘M` で 36px のミニバーに折りたたみ。

---

## ターミナルのタブ・ウインドウに自動追従

<div align="center">
  <img src="docs/images/per-tab-tracking-ja.png" alt="Ghostty、Orca、ブラウザ間でのタブ・アプリ自動追従" width="96%" />
</div>

### 対応ターミナル

| ターミナル | タブの識別 | タブ切替への追従 | ターミナルへ送信 (`⌘↩` / `⇧⌘↩`) | 必要な権限 | 実機確認 |
| --- | --- | --- | --- | --- | --- |
| **Ghostty** | TTY からタブ ID を特定（TTY を取得できない版では前面のタブ） | 対応 | 元のタブへ直接送信 | オートメーション | 1.4.0 で識別と送信を確認 |
| **WezTerm** | ペイン ID（`WEZTERM_PANE`） | 対応（`wezterm cli`） | 元のペインへ直接送信 | 不要 | 20240203 で追従と送信を確認 |
| **Orca** | タブ ID（`ORCA_PANE_KEY`） | 対応（`orca` CLI） | 元のターミナルへ直接送信 | 不要 | 1.4.261: 追従と送信を確認 |
| **iTerm2** | セッション ID | 対応 | 元のセッションへ直接送信 | オートメーション | 3.7.11: 追従と送信を確認 |
| **Terminal.app** | TTY | 対応 | クリップボードへコピーして前面に表示 | オートメーション | macOS 26: ウインドウの追従とコピーを確認 |
| **Warp** | タブは識別できず、アプリ全体で 1 つのメモを共有 | アプリ単位 | クリップボードへコピーして前面に表示 | 不要 | 未確認 |
| **その他** | TTY | 非対応（別アプリへ移ると隠れるため、`!m` で再表示） | クリップボードへコピー | 不要 | 未確認 |

**メモのタブへ送れないときに、別のタブへ送ることはありません。** そのタブが閉じられている、ターミナルが応答しない、権限がないといった場合は、メモをクリップボードへコピーして「クリップボードへ」と表示します。

- **画面分割**: Ghostty と Orca では 1 つのタブで 1 つのメモを共有し、Ghostty ではタブ内で選択中のペインへ送信します。iTerm2 と WezTerm ではペインごとに別のメモになります。
- **Terminal.app など TTY で識別するターミナル**: タブを閉じた後に macOS が同じ TTY を再利用すると、新しいタブに閉じたタブのメモが表示されることがあります。不要なメモは `!m -c` でクリアしてください。
- **AI CLI**: `!m` は Claude Code のほか、Codex CLI 0.180.0 と Antigravity CLI 1.6.4 で動作を確認しています。Gemini CLI は未確認です。
- **tmux と古い Ghostty**: tmux の中や、TTY を取得できない版の Ghostty では、元のタブを特定できません。`!m` を実行した時点で前面にあるタブのメモとして扱い、送信先もそのタブになります。

---

## 下書きしたプロンプトを AI CLI へ直接送信

<div align="center">
  <img src="docs/images/send-to-terminal-ja.png" alt="QuickMemo で選択したプロンプト下書きを Ghostty の Claude Code へ Cmd+Return で直接貼り付け" width="96%" />
</div>

- **選択範囲を賢く送信**: 一部を選択していればその選択部分だけを、未選択時は現在のページ全文を送信します。
- **複数行プロンプトも安全**: Ghostty の `input text`、WezTerm の `wezterm cli send-text`、Orca の `orca terminal send`、iTerm2 の `write text`（bracketed paste 付き）で、まとめて貼り付けます。Orca と iTerm2 では、macOS 標準の bash 3.2 のように bracketed paste に対応しないシェルへ送ると、改行のたびにその行が実行され、`00~` などの余分な文字も入ります。
- **2つの送信モード**:
  - `⌘↩` — 元のターミナルの入力欄へ貼り付け（送信前に `@file` 指定や微調整をしたい時に最適）。
  - `⇧⌘↩` — 貼り付けてそのまま Enter 送信。AI CLI の設定で Enter を改行に割り当てている場合は送信されないため、ご自身の送信キーを押してください。

---

## シンプルなのに頼れるネイティブ機能

<div align="center">
  <img src="docs/images/features-showcase-ja.png" alt="QuickMemo の機能一覧: 6色のカラーラベル、最大5つのサブページ、軽量 Markdown とチェックリスト、ミニバー折りたたみと不透明度調整" width="96%" />
</div>

- **タブ別カラーラベル (`⌘1`〜`⌘6` / `--color`)**: 標準・青・緑・黄・赤・紫の 6 色でタスクや環境をひと目で識別。
- **タブ内サブページ (`⌘T`, `⌘⇧[`, `⌘⇧]`, `⌘⇧W`)**: 1つのターミナルタブ内で最大 5 ページに分割でき、ページごとに独立した Undo 履歴を保持します。
- **軽量 Markdown & チェックリスト**: プレーンテキストのまま `# 見出し`・`**太字**`・`` `コード` ``・`> 引用`・` ```コードブロック``` ` を色付け表示。`[ ]` のクリックや `⌘L` でトグル、`Return` でリスト自動継続、`Tab` / `⇧Tab` でインデント調整でき、日本語 IME 変換中も邪魔しません。
- **ミニバー折りたたみ (`⌘M`) & 不透明度調整 (`⌘[` / `⌘]`)**: ヘッダだけの 36px ミニバーに折りたたんだり、`45%`〜`100%` の半透明にして裏のログを見ながらメモできます。
- **既定では残さない + Markdown エクスポート**: メモはメモリ（RAM）上に保持され、終了（`⌘Q` / `!m -q`）で破棄されます。残したい時は `⌘S` / `⌘⇧S` / `!m --export` で Markdown に書き出せます（自分だけが読める `0600` で保存）。再起動後も使いたい場合は[保存](#メモの保存復元検索)をオンにしてください。
- **プロンプトテンプレート**: よく使うプロンプトを保存し、`!m --template <名前>` またはメニューバーから挿入できます。

---

## メモの保存・復元・検索

保存は**既定でオフ**です。使う場合は、メニューバーの「メモの保存」で 1日・7日・30日 のいずれかを選んでください。

- **QuickMemo の再起動後**: ターミナルが起動したままなら、メモは元のタブに戻ります。最初は隠れているため、タブで `!m` を実行して表示してください。
- **ターミナルの終了後**: QuickMemo が動いていれば、保存がオフでも同じ動作になります。タブ ID が無関係なタブに再利用されることがあるため、推測したタブには結び付けず、別に保持します。メニューバーの「タブ別メモ一覧」で選ぶか、`!m --restore` を実行すると、現在のタブへ移せます。
- **検索**: `!m --find` はタイトルと本文が対象です。保存しないメモは検索されません。
- **削除**: メモをクリアすると、保存ファイルからも消えます。「保存しない」を選ぶと保存ファイルを削除します。期限切れのメモは、次に QuickMemo が動いたときに消えます。

> **メモは暗号化せずに保存されます。** 保存先は `~/Library/Application Support/QuickMemo/memos.json` で、読めるのは自分の macOS アカウントだけです。Time Machine の対象からも外しています。API キーなどを含むメモでは、`!m --no-save` または「このタブのメモは保存しない」を使用してください。この設定は QuickMemo を終了するまで有効です。再起動後は設定し直してください。

テンプレートは `~/Library/Application Support/QuickMemo/Templates` にある Markdown ファイルです。保存の設定に関係なく残り、好みのエディタで編集・削除できます。

---

## 画面共有中にメモを隠す

- **プライバシーモード**（メモ右上の斜線付きの目のボタン、`⇧⌘H`、またはメニューバー）: ワンクリックですべてのメモを隠します。タブを切り替えても、`!m` を実行しても、QuickMemo を再起動しても表示されません。`!m` で追加した内容は記録されます。オンの間はメニューバーのアイコンが斜線付きの目に変わります。解除するには、メニューバーで「プライバシーモード」を選びます。
- **画面共有・録画にメモを映さない**（メニューバー、初期設定はオフ）: 自分の画面には表示したまま、画面共有や録画には映しません。macOS 26.7 の ScreenCaptureKit による連続キャプチャで確認しています。ほかの版や各会議アプリでは未確認です。

> 「映さない」設定の対象はメモのウインドウだけです。メニューやダイアログ（「タブ別メモ一覧」のタブ名など）は映ることがあります。見られては困るメモがあるときはプライバシーモードを使い、「映さない」設定に頼る前に試し録画で確認してください。

---

## macOS ライト・ダーク & 日英ネイティブUI

<div align="center">
  <img src="docs/images/bilingual-light-dark.png" alt="日本語ライトモードと英語ダークモードの QuickMemo およびメニューバー操作メニュー" width="96%" />
</div>

`LSUIElement` による軽量なメニューバー常駐アプリ（`note.text` アイコン）として動作し、`NSVisualEffectView` によるすりガラス質感、ライト／ダーク外観、日本語／英語 UI が macOS 設定に自動追従します（`QUICK_MEMO_LANG=en|ja` で上書き可能）。

---

## インストール

### 動作環境

- **macOS 13.0 以降**（Universal Binary: Apple Silicon `arm64` + Intel `x86_64`）
- ソースからビルドする場合は Xcode Command Line Tools（`xcode-select --install`）が必要です

### 方法1: Homebrew（おすすめ）

```bash
brew install --cask HR0101/tap/quickmemo   # インストール
brew upgrade --cask quickmemo              # 更新
brew uninstall --cask quickmemo            # アンインストール（--zap を付けると設定も削除）
```

`quick-memo` / `memo` / `m` コマンドも導入されます。次の点に注意してください。

- **初回と更新のたびに許可が必要です**: 有料の Apple Developer ID で署名していないため、そのままでは macOS にブロックされます。配布元を確認したうえで、インストール後に表示される `xattr` コマンドを実行してください。Ghostty などのオートメーションも、更新後に再度許可を求められる場合があります。
- **保存がオフの場合、更新とアンインストールでメモは消えます**: どちらも QuickMemo を終了させます。必要なメモは先に `!m --export` で書き出してください。書き出したファイルは削除されませんが、`--zap` を付けると保存したメモとテンプレートも削除されます。
- **以前に `install.sh` や `make install` で導入した場合**: `~/.local/bin` の `quick-memo` / `memo` / `m` が優先されることがあるため、先に削除してください。

### 方法2: ソースからビルド

外部ライブラリ不要・`swiftc` のみで数秒でビルドできます：

```bash
git clone https://github.com/HR0101/QuickMemo.git
cd QuickMemo
make install
```

Universal Binary の `QuickMemo.app` と `quick-memo` CLI をビルドし、`~/.local/bin` に `quick-memo` / `memo` / `m` をリンクします（1文字コマンド `m` が不要な場合は `./scripts/install.sh --no-short-alias` を使用してください）。

### 方法3: Release アーカイブからインストール

1. [GitHub Releases](https://github.com/HR0101/QuickMemo/releases) から `QuickMemo-v0.5.2-macos-universal.zip` をダウンロードして解凍します。
2. 同梱のインストーラを実行します：

```bash
cd QuickMemo-v0.5.2-macos-universal
./install.sh
```

> **Gatekeeper に関する補足**: リリースバイナリは有料の Apple Developer ID 署名ではなくアドホック署名のため、ダウンロードしたアーカイブは macOS により隔離属性が付与される場合があります。ソースから `make install` するか、必要に応じて `xattr -dr com.apple.quarantine ~/Applications/QuickMemo.app ~/.local/bin/quick-memo` で隔離属性を解除してください。

`~/.local/bin` に PATH が通っていない場合は `~/.zshrc` に追記してください：

```bash
export PATH="$HOME/.local/bin:$PATH"
```

---

## 使い方とショートカット

### AI CLI（Claude Code / Codex CLI / Gemini CLI）やシェル内から

```bash
!memo                              # 現在のタブ用のメモウインドウを開く
!m                                 # 短縮コマンド
!memo APIのエラー型を確認           # 現在のタブのメモに追記して開く
!m --page 2 プロンプト下書き        # 現在タブのページ2に追記して開く
!m --color blue PR確認ポイント      # タブカラー設定（none, blue, green, amber, red, purple）
!m -r 新しい一時メモ                # 現在のページを置き換えて開く
!m -l                              # メモを保持しているタブ一覧を表示
!m --export                        # 現在タブのメモを Markdown ファイルに書き出す
!m -c                              # 現在のタブのメモをクリア
!m -c -a                           # 全タブのメモをクリア
!m -t                              # 現在のタブのメモ表示を切り替え
!m -H                              # 現在のタブのメモを閉じる（内容はメモリ保持）
!m -p                              # 現在のタブのメモを標準出力へ表示
!m -y                              # 現在のタブのメモをクリップボードへコピー
!m -q                              # QuickMemo を終了（保存がオフなら全メモ破棄）
!m --template review               # テンプレート「review」を挿入
!m --save-template review          # 現在のページをテンプレートとして保存（上書きは -r）
!m --find "api エラー" --since 7d   # 保存したメモを検索（保存がオンの場合）
!m --restore                       # 最後に更新した復元メモを現在のタブへ移す
!git diff --stat | m -             # パイプ入力を現在のタブへ追記
```

<details>
<summary><strong>すべての CLI オプション一覧</strong></summary>

| オプション | 説明 |
| --- | --- |
| `-r, --replace` | 追記ではなく現在のページ内容を置き換える |
| `--page <1..5>` | 現在のタブ内の指定サブページ（`1..5`）を対象にする |
| `--color <name>` | タブのカラーラベルを設定（`none`, `blue`, `green`, `amber`, `red`, `purple`） |
| `--export [path]` | 現在のタブのメモを Markdown ファイルとして書き出す |
| `-c, --clear` | 現在のタブのメモをクリア（`-a/--all` や `-o/--open` と併用可） |
| `-t, --toggle` | 現在のタブのメモ表示を切り替え |
| `-H, --hide` | 現在のタブのメモを閉じる（内容はメモリに保持） |
| `-p, --print` | 現在のタブのメモを標準出力へ出力 |
| `-y, --copy` | 現在のタブのメモをクリップボードへコピー |
| `-l, --list` | メモを保持中のタブ一覧を表示 |
| `--pin` / `--unpin` | 現在のタブの常に最前面表示（ピン留め）をオン／オフ |
| `--no-focus` | ターミナルからフォーカスを奪わずにメモを開く・更新 |
| `-, --stdin` | 標準入力からテキストを読み込んで現在のタブへ追記 |
| `-q, --quit` | QuickMemo バックグラウンドアプリを終了（保存がオフなら全メモを破棄） |
| `-f, --find <text>` | 保存したメモをタイトルと本文から検索し、新しい順に表示 |
| `--since <when>` | 指定した時点以降に更新したメモに絞り込む（`7d`、`12h`、`2026-12-27` など。`--find` なしでも使用可） |
| `--restore [id]` | 復元したメモを現在のタブへ移す（`id` を省略すると最後に更新したもの） |
| `--no-save` / `--allow-save` | QuickMemo の終了まで、現在のタブのメモをディスクに保存しない / 保存を許可する |
| `--template <name>` | テンプレートを現在のページに挿入 |
| `--templates` | テンプレートの一覧を表示 |
| `--save-template <name>` | 現在のページをテンプレートとして保存（上書きは `-r`） |
| `--delete-template <name>` | テンプレートを削除 |

</details>

### ショートカット一覧

| カテゴリ | ショートカット | 動作 |
| --- | --- | --- |
| **開閉・送信** | `⌃⌥M`（グローバル） | 現在のタブのメモを開く・フォーカス／ターミナルへ戻る *（メニューバーから変更可）* |
| | `⌘↩` | 選択範囲（未選択時は全文）を元のターミナルへ貼り付け |
| | `⇧⌘↩` | 選択範囲（未選択時は全文）を貼り付けて Enter 送信 |
| | `Esc` / `⌘W` | このタブのメモを閉じて元のターミナルへ戻る（内容はメモリ保持） |
| **編集・Markdown** | `⌘L` / `[ ]` クリック | チェックリスト `[ ]` ↔ `[x]` をトグル |
| | `Tab` / `⇧Tab` | インデント / インデント解除 |
| | `⌘F` / `⌘G` | メモ内検索 / 次を検索 |
| | `⌘⇧C` / `⌘K` | 全文コピー / ページクリア（`⌘Z` で元に戻せます） |
| **サブページ・色** | `⌘T` / `⌘⇧W` | サブページ追加（最大5ページ）/ 現在のサブページを削除 |
| | `⌘⇧[` / `⌘⇧]` | 前のサブページ / 次のサブページへ切替 |
| | `⌘1`〜`⌘6` | カラーラベル切替（標準・青・緑・黄・赤・紫） |
| **ウインドウ・保存** | `⌘M` | ミニバーに折りたたむ / 展開 |
| | `⌘[` / `⌘]` | ウインドウ不透明度を下げる / 上げる（`45%`〜`100%`） |
| | `⌘P` | 常に最前面表示（ピン留め）を切り替え |
| | `⇧⌘H` | プライバシーモードをオン（解除はメニューバーから） |
| | `⌘+` / `⌘-` / `⌘0` | 文字サイズ拡大・縮小・リセット |
| | `⌘S` / `⌘⇧S` | Markdown として保存… / クイック保存 |
| | `⌘Q` | QuickMemo を終了（保存がオフなら全メモを破棄） |

---

## 権限とトラブルシューティング

- **Ghostty / iTerm2 / Terminal.app 利用時のオートメーション許可**:
  初めて Ghostty などのタブ追従や送信を行う際、「"QuickMemo" が "Ghostty" を制御するためのアクセスを求めています」と表示されますので「許可」を選択してください。誤って拒否した場合は「システム設定 → プライバシーとセキュリティ → オートメーション → QuickMemo」からオンにできます。
- **アクセシビリティ権限・入力監視**:
  **不要です。** グローバルショートカットは Carbon `RegisterEventHotKey`（`⌃⌥M`, `⌥Space`, `⌃Space`, `⌘⇧M`, `無効`）、CLI 連携は権限 `0600` のローカル Unix ドメインソケット（`/tmp/quick-memo-$UID/ipc.sock`）、タブ検出は Ghostty 公式 AppleScript / Orca CLI / `CGWindowListCopyWindowInfo` を使用しています。

---

## コントリビューション・ライセンス

プルリクエストや Issue は歓迎します。開発手順は [CONTRIBUTING.md](CONTRIBUTING.md)、更新履歴は [CHANGELOG.md](CHANGELOG.md) をご覧ください。  
[MIT License](LICENSE) の下で公開されています。
