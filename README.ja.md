<div align="center">

# QuickMemo

**ターミナル上の AI CLI（Claude Code / Codex CLI / Gemini CLI）作業に特化した、タブ・ウインドウ追従型の macOS ネイティブ一時メモツール**

[English](README.md) · [日本語](README.ja.md)

[![CI](https://github.com/HR0101/QuickMemo/actions/workflows/ci.yml/badge.svg)](https://github.com/HR0101/QuickMemo/actions/workflows/ci.yml)
[![Platform](https://img.shields.io/badge/platform-macOS%2013%2B%20(Universal)-0A84FF?style=flat)](https://github.com/HR0101/QuickMemo/releases)
[![Swift 6](https://img.shields.io/badge/Swift-6%20%C2%B7%20%E5%A4%96%E9%83%A8%E4%BE%9D%E5%AD%98%E3%82%BC%E3%83%AD-F05138?style=flat)](#インストール)
[![License: MIT](https://img.shields.io/badge/License-MIT-34C759?style=flat)](LICENSE)

[動作デモ](#-動作デモ) · [タブ自動追従](#-ターミナルのタブウインドウに自動追従) · [プロンプト送信](#-下書きしたプロンプトを-ai-cli-へ直接送信) · [機能紹介](#-シンプルなのに頼れるネイティブ機能) · [インストール](#-インストール) · [コマンド・ショートカット](#-使い方とショートカット)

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

## 🎬 動作デモ

<div align="center">
  <img src="docs/images/demo-workflow-ja.gif" alt="QuickMemo 動作デモ: !m 起動、チェックリストクリック、タブ切替による自動追従、Cmd+Return 貼付、ミニバー折りたたみ" width="88%" />
</div>

1. AI CLI 内から `!m --color blue` で起動（非ブロッキングですぐターミナルへ復帰）。
2. `[ ]` をクリックまたは `⌘L` で即座にチェック切替（完了行には取り消し線）。
3. 別タブへ移動すると、タブごとのメモ・カラー・位置へ自動で切り替わります。
4. 下書きができたら `⌘↩`（そのまま送信するなら `⇧⌘↩`）で元の AI CLI へ直接貼り付け。
5. 画面を広く使いたい時は `⌘M` で 36px のミニバーに折りたたみ。

---

## 🧭 ターミナルのタブ・ウインドウに自動追従

<div align="center">
  <img src="docs/images/per-tab-tracking-ja.png" alt="Ghostty、Orca、ブラウザ間でのタブ・アプリ自動追従" width="96%" />
</div>

### 対応ターミナル

| ターミナル | タブ・ウインドウ自動追従 | ターミナルへ送信 (`⌘↩` / `⇧⌘↩`) | タブごとの位置・メモ保持 |
| --- | --- | --- | --- |
| **Ghostty** | 対応（AppleScript タブID） | 対応（`input text` / `send key`） | 対応 |
| **Orca** | 対応（`ORCA_PANE_KEY` + `orca` CLI） | 対応（`orca terminal send`） | 対応 |
| **iTerm2** | 対応（AppleScript セッションID） | 対応（`write text`） | 対応 |
| **Terminal.app** | 対応（AppleScript TTY） | クリップボード経由 + フォーカス復帰 | 対応 |
| **WezTerm / その他** | 環境変数 / TTY フォールバック | クリップボード経由 + フォーカス復帰 | 対応 |

---

## ⚡ 下書きしたプロンプトを AI CLI へ直接送信

<div align="center">
  <img src="docs/images/send-to-terminal-ja.png" alt="QuickMemo で選択したプロンプト下書きを Ghostty の Claude Code へ Cmd+Return で直接貼り付け" width="96%" />
</div>

- **選択範囲を賢く送信**: 一部を選択していればその選択部分だけを、未選択時は現在のページ全文を送信します。
- **複数行プロンプトも安全**: Ghostty の `input text`、Orca のブラケットペースト対応 `orca terminal send`、iTerm2 の `write text` を使うため、途中の改行で誤送信されません。
- **2つの送信モード**:
  - `⌘↩` — 元のターミナルの入力欄へ貼り付け（送信前に `@file` 指定や微調整をしたい時に最適）。
  - `⇧⌘↩` — 貼り付けてそのまま Enter 送信。

---

## ✨ シンプルなのに頼れるネイティブ機能

<div align="center">
  <img src="docs/images/features-showcase-ja.png" alt="QuickMemo の機能一覧: 6色のカラーラベル、最大5つのサブページ、軽量 Markdown とチェックリスト、ミニバー折りたたみと不透明度調整" width="96%" />
</div>

- **タブ別カラーラベル (`⌘1`〜`⌘6` / `--color`)**: 標準・青・緑・黄・赤・紫の 6 色でタスクや環境をひと目で識別。
- **タブ内サブページ (`⌘T`, `⌘⇧[`, `⌘⇧]`, `⌘⇧W`)**: 1つのターミナルタブ内で最大 5 ページに分割でき、ページごとに独立した Undo 履歴を保持します。
- **軽量 Markdown & チェックリスト**: プレーンテキストのまま `# 見出し`・`**太字**`・`` `コード` ``・`> 引用`・` ```コードブロック``` ` を色付け表示。`[ ]` のクリックや `⌘L` でトグル、`Return` でリスト自動継続、`Tab` / `⇧Tab` でインデント調整でき、日本語 IME 変換中も邪魔しません。
- **ミニバー折りたたみ (`⌘M`) & 不透明度調整 (`⌘[` / `⌘]`)**: ヘッダだけの 36px ミニバーに折りたたんだり、`45%`〜`100%` の半透明にして裏のログを見ながらメモできます。
- **一時メモ特化 + Markdown エクスポート**: メモはメモリ（RAM）上にのみ保持され、終了（`⌘Q` / `!m -q`）で綺麗に破棄。残したい時だけ `⌘S` / `⌘⇧S` / `!m --export` で Markdown 書き出しできます。

---

## 🌗 macOS ライト・ダーク & 日英ネイティブUI

<div align="center">
  <img src="docs/images/bilingual-light-dark.png" alt="日本語ライトモードと英語ダークモードの QuickMemo およびメニューバー操作メニュー" width="96%" />
</div>

`LSUIElement` による軽量なメニューバー常駐アプリ（`note.text` アイコン）として動作し、`NSVisualEffectView` によるすりガラス質感、ライト／ダーク外観、日本語／英語 UI が macOS 設定に自動追従します（`QUICK_MEMO_LANG=en|ja` で上書き可能）。

---

## 📦 インストール

### 動作環境

- **macOS 13.0 以降**（Universal Binary: Apple Silicon `arm64` + Intel `x86_64`）
- ソースからビルドする場合は Xcode Command Line Tools（`xcode-select --install`）が必要です

### 方法1: ソースからビルド（おすすめ）

外部ライブラリ不要・`swiftc` のみで数秒でビルドできます：

```bash
git clone https://github.com/HR0101/QuickMemo.git
cd QuickMemo
make install
```

Universal Binary の `QuickMemo.app` と `quick-memo` CLI をビルドし、`~/.local/bin` に `quick-memo` / `memo` / `m` をリンクします（1文字コマンド `m` が不要な場合は `./scripts/install.sh --no-short-alias` を使用してください）。

### 方法2: Release アーカイブからインストール

1. [GitHub Releases](https://github.com/HR0101/QuickMemo/releases) から `QuickMemo-v0.3.0-macos-universal.zip` をダウンロードして解凍します。
2. 同梱のインストーラを実行します：

```bash
cd QuickMemo-v0.3.0-macos-universal
./install.sh
```

> **Gatekeeper に関する補足**: リリースバイナリは有料の Apple Developer ID 署名ではなくアドホック署名のため、ダウンロードしたアーカイブは macOS により隔離属性が付与される場合があります。ソースから `make install` するか、必要に応じて `xattr -cr ~/Applications/QuickMemo.app` で隔離属性を解除してください。

`~/.local/bin` に PATH が通っていない場合は `~/.zshrc` に追記してください：

```bash
export PATH="$HOME/.local/bin:$PATH"
```

---

## ⌨️ 使い方とショートカット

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
!m -q                              # QuickMemo を終了（全メモ破棄）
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
| `-q, --quit` | QuickMemo バックグラウンドアプリを終了し、全メモを破棄 |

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
| | `⌘+` / `⌘-` / `⌘0` | 文字サイズ拡大・縮小・リセット |
| | `⌘S` / `⌘⇧S` | Markdown として保存… / クイック保存 |
| | `⌘Q` | QuickMemo を終了（全タブの一時メモを破棄） |

---

## 🔒 権限とトラブルシューティング

- **Ghostty 利用時のオートメーション許可**:
  初めて Ghostty のタブ追従や送信を行う際、「"QuickMemo" が "Ghostty" を制御するためのアクセスを求めています」と表示されますので「許可」を選択してください。誤って拒否した場合は「システム設定 → プライバシーとセキュリティ → オートメーション → QuickMemo」からオンにできます。
- **アクセシビリティ権限・入力監視**:
  **不要です。** グローバルショートカットは Carbon `RegisterEventHotKey`（`⌃⌥M`, `⌥Space`, `⌃Space`, `⌘⇧M`, `無効`）、CLI 連携は権限 `0600` のローカル Unix ドメインソケット（`/tmp/quick-memo-$UID/ipc.sock`）、タブ検出は Ghostty 公式 AppleScript / Orca CLI / `CGWindowListCopyWindowInfo` を使用しています。

---

## 🤝 コントリビューション・ライセンス

プルリクエストや Issue は歓迎します。開発手順は [CONTRIBUTING.md](CONTRIBUTING.md)、更新履歴は [CHANGELOG.md](CHANGELOG.md) をご覧ください。  
[MIT License](LICENSE) の下で公開されています。
