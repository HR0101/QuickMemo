# QuickMemo

[English](README.md) | [日本語](README.ja.md)

[![CI](https://github.com/HR0101/QuickMemo/actions/workflows/ci.yml/badge.svg)](https://github.com/HR0101/QuickMemo/actions/workflows/ci.yml)
[![Platform](https://img.shields.io/badge/platform-macOS%2013%2B%20(Universal)-blue)](#動作環境)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)

**ターミナル上で AI CLI（Claude Code / Codex CLI / Gemini CLI など）を使っている時に、`!memo` や `!m`・グローバルショートカット（`⌃⌥M`）で「タブ・ウインドウごとの一時メモ」を出せる macOS ネイティブのフローティングツールです。**

複数のターミナルタブやウインドウで AI CLI を並列稼働させている時、それぞれのタブに専用のメモウインドウを置けます。タブを移動するとメモも自動で切り替わり、ブラウザ等へ移動すると自動で隠れ、下書きしたプロンプトは `⌘↩` で元の AI CLI 入力欄へ直接送信できます。

---

## 主な特徴

- **AI CLI を止めない非ブロッキング起動**:
  - `!memo` / `!m` を実行すると即座にプロンプトへ戻るため、AI の応答や作業をブロックしません。
- **ターミナルのタブ・ウインドウに自動追従**:
  - **Ghostty** と **Orca**（および `Terminal.app` / `iTerm2` / `WezTerm`）のアクティブなタブに自動追従します。
  - タブを移動すると前のタブのメモは隠れ、移動先のタブで開いていた別メモがあればフォーカスを奪わずに再表示されます（まだ `!memo` していないタブでは非表示）。
  - ブラウザやエディタなど別アプリへ切り替えると自動で隠れ、ターミナルへ戻ると元の位置・サイズで再表示されます。
- **ターミナルへワンキー貼り付け・送信 (`⌘↩` / `⇧⌘↩`)**:
  - 選択範囲（未選択時はページ全文）を、元の Ghostty / Orca / iTerm2 タブの入力欄へ直接投入できます。
  - `⌘↩` で貼り付け（複数行プロンプト下書きの投入に最適）、`⇧⌘↩` で貼り付けてそのまま Enter 送信します。
- **グローバルショートカット (`⌃⌥M`)**:
  - `!memo` を打たなくても、今開いているタブのメモへ一発で開閉・フォーカス往復できます（メニューバーから `⌃⌥M`, `⌥Space`, `⌃Space`, `⌘⇧M`, `無効` に変更可能）。
- **シンプルなのに高機能なエディタ**:
  - **タブ内サブページ**: 1つのターミナルタブ内で最大5ページ分割（`⌘T`, `⌘⇧[`, `⌘⇧]`, `⌘⇧W`）、ページごとに独立した Undo 履歴。
  - **カラーラベル・不透明度・折りたたみ**: タブ別カラー（`⌘1`〜`⌘6`）、不透明度調整（`⌘[` / `⌘]`）、ミニバー折りたたみ（`⌘M`）。
  - **軽量 Markdown & チェックリスト**: プレーンテキストのまま `# 見出し`・`` `コード` ``・`**太字**`・`- [ ]` を色付け表示。`⌘L` または `[ ]` クリックでチェック切替、`Return` でリスト自動継続、`Tab` / `⇧Tab` でインデント調整。日本語 IME 変換中も邪魔しません。
  - **一時メモ特化 + Markdown エクスポート**: 通常はメモリ上にのみ保持し終了（`⌘Q` / `!m -q`）で破棄、残したい内容は `⌘S` / `⌘⇧S` / `!m --export` で Markdown 書き出し可能。
- **日英自動切替UI**: macOS の言語設定に応じて日本語 / 英語 UI が自動で切り替わります（`QUICK_MEMO_LANG=en|ja` で上書き可能）。

---

## 対応ターミナル

| ターミナル | タブ・ウインドウ自動追従 | ターミナルへ送信 (`⌘↩` / `⇧⌘↩`) | タブごとの位置・メモ保持 |
| --- | --- | --- | --- |
| **Ghostty** | 対応（AppleScript タブID） | 対応（`input text` / `send key`） | 対応 |
| **Orca** | 対応（`ORCA_PANE_KEY` + レイアウトCLI） | 対応（`orca terminal send`） | 対応 |
| **iTerm2** | 対応（AppleScript セッションID） | 対応（`write text`） | 対応 |
| **Terminal.app** | 対応（AppleScript TTY） | クリップボード経由 + フォーカス復帰 | 対応 |
| **WezTerm / その他** | 環境変数 / TTY フォールバック | クリップボード経由 + フォーカス復帰 | 対応 |

---

## 動作環境

- **macOS 13.0 以降**（Universal Binary: Apple Silicon `arm64` + Intel `x86_64`）
- ソースからビルドする場合は Xcode Command Line Tools（`xcode-select --install`）が必要です

---

## インストール

### 方法1: ソースからビルド（おすすめ）

外部ライブラリ不要・`swiftc` のみで数秒でビルドできます:

```bash
git clone https://github.com/HR0101/QuickMemo.git
cd QuickMemo
make install
```

Universal Binary の `QuickMemo.app` と `quick-memo` CLI をビルドし、`~/.local/bin` に `quick-memo` / `memo` / `m` をリンクします（1文字コマンド `m` が不要な場合は `./scripts/install.sh --no-short-alias` を使用してください）。

### 方法2: Release アーカイブからインストール

1. [GitHub Releases](https://github.com/HR0101/QuickMemo/releases) から `QuickMemo-v0.3.0-macos-universal.zip` をダウンロードして解凍します。
2. 同梱のインストーラを実行します:

```bash
cd QuickMemo-v0.3.0-macos-universal
./install.sh
```

> **Gatekeeper に関する補足**: リリースバイナリは有料の Apple Developer ID 署名ではなくアドホック署名のため、ダウンロードしたアーカイブは macOS により隔離属性が付与される場合があります。ソースから `make install` するか、必要に応じて `xattr -cr ~/Applications/QuickMemo.app` で隔離属性を解除してください。

`~/.local/bin` に PATH が通っていない場合は `~/.zshrc` に追記してください:

```bash
export PATH="$HOME/.local/bin:$PATH"
```

---

## 使い方

### AI CLI（Claude Code / Codex CLI / Gemini CLI）やシェル内から

```text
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

### ショートカット一覧

| ショートカット | 動作 |
| --- | --- |
| `⌃⌥M`（グローバル） | 現在のタブのメモを開く・フォーカス／ターミナルへ戻る |
| `⌘↩` | 選択範囲（未選択時は全文）を元のターミナルへ貼り付け |
| `⇧⌘↩` | 選択範囲（未選択時は全文）を貼り付けて Enter 送信 |
| `⌘L` / `[ ]` クリック | チェックリスト `[ ]` ↔ `[x]` をトグル |
| `Tab` / `⇧Tab` | インデント / インデント解除 |
| `⌘T` / `⌘⇧[` / `⌘⇧]` / `⌘⇧W` | サブページ追加 / 前後切替 / ページ削除 |
| `⌘1`〜`⌘6` | カラーラベル切替（標準・青・緑・黄・赤・紫） |
| `⌘M` | ミニバーに折りたたむ / 展開 |
| `⌘[` / `⌘]` | ウインドウ不透明度を下げる / 上げる |
| `⌘P` | 常に最前面表示（ピン留め）を切り替え |
| `⌘S` / `⌘⇧S` | Markdown として保存… / クイック保存 |
| `⌘⇧C` / `⌘K` | 全文コピー / ページクリア（`⌘Z` で元に戻せます） |
| `⌘F` / `⌘G` | メモ内検索 / 次を検索 |
| `⌘+` / `⌘-` / `⌘0` | 文字サイズ拡大・縮小・リセット |
| `Esc` / `⌘W` | このタブのメモを閉じて元のターミナルへ戻る |
| `⌘Q` | QuickMemo を終了（全タブの一時メモを破棄） |

---

## 権限とトラブルシューティング

- **Ghostty 利用時のオートメーション許可**:
  初めて Ghostty のタブ追従や送信を行う際、「"QuickMemo" が "Ghostty" を制御するためのアクセスを求めています」と表示されますので「許可」を選択してください。誤って拒否した場合は「システム設定 → プライバシーとセキュリティ → オートメーション → QuickMemo」からオンにできます。
- **アクセシビリティ権限・入力監視**:
  不要です。グローバルショートカットは Carbon `RegisterEventHotKey`、タブ検出は Ghostty 公式 AppleScript / Orca CLI / `CGWindowListCopyWindowInfo` を使用しています。

---

## コントリビューション・ライセンス

プルリクエストや Issue は歓迎します。開発手順は [CONTRIBUTING.md](CONTRIBUTING.md)、更新履歴は [CHANGELOG.md](CHANGELOG.md) をご覧ください。  
[MIT License](LICENSE) の下で公開されています。
