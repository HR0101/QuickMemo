<div align="center">

# QuickMemo

**ターミナルのタブごとに、専用のメモを。**

Claude Code、Codex CLI、Antigravity CLI の横に置く、macOS 用のメモアプリです。<br />
AI への指示を書きためて、1 件ずつ送れます。

[English](README.md) · [日本語](README.ja.md)

[![CI](https://github.com/HR0101/QuickMemo/actions/workflows/ci.yml/badge.svg)](https://github.com/HR0101/QuickMemo/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/HR0101/QuickMemo?color=0A84FF)](https://github.com/HR0101/QuickMemo/releases)
[![macOS 13+](https://img.shields.io/badge/macOS-13%2B-0A84FF)](#インストール)
[![License: GPL v3](https://img.shields.io/badge/License-GPLv3-0A84FF)](LICENSE)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/demo-ja-dark.gif" />
  <img src="docs/images/demo-ja-light.gif" alt="⌥⌘↩ を押すたびに、メモの未完了の項目が 1 件ずつ AI へ送られ、完了の印が付く。タブを切り替えると、メモも入れ替わる" width="100%" />
</picture>

<sub>メモは実際の画面、ターミナルは簡略化したイラストです。</sub>

</div>

## インストール

```bash
brew install --cask HR0101/tap/quickmemo
```

有料の Apple Developer ID で署名していないため、そのままでは macOS にブロックされます。配布元を確認したうえで、**インストール後に表示される `xattr` コマンド**を実行してください。更新のたびに必要です。

<details>
<summary><strong>更新・アンインストール・ほかの入れ方</strong></summary>

macOS 13 以降（Apple シリコン / Intel）で動きます。

**更新とアンインストール**

```bash
brew upgrade --cask quickmemo
brew uninstall --cask quickmemo   # --zap を付けると設定、保存したメモ、テンプレートも削除
```

どちらも QuickMemo を終了させるため、[保存](docs/saving.ja.md)がオフならメモは消えます。必要なメモは先に `!m --export` で書き出してください。オートメーションの許可を、もう一度求められることもあります。

**ソースからビルド**（Xcode Command Line Tools が必要です）

```bash
git clone https://github.com/HR0101/QuickMemo.git
cd QuickMemo
make install
```

`~/.local/bin` に `quick-memo`・`memo`・`m` をリンクします。`m` が不要なら `./scripts/install.sh --no-short-alias` を使ってください。

**配布ファイルから**

```bash
curl -fLO https://github.com/HR0101/QuickMemo/releases/latest/download/install.sh
bash install.sh --release latest
```

[Releases](https://github.com/HR0101/QuickMemo/releases) から zip を取得し、SHA-256 で壊れていないことを確かめてから、`~/Applications` と `~/.local/bin` に入れます。更新するときも同じです。zip を自分で展開した場合は、中の `./install.sh` を実行してください。macOS にブロックされたときは、次のコマンドで許可します。

```bash
xattr -dr com.apple.quarantine ~/Applications/QuickMemo.app ~/.local/bin/quick-memo
```

`make install` と `install.sh` を使う場合は、`~/.local/bin` に PATH を通してください。取り除くときや、Homebrew に切り替えるときは、QuickMemo を終了してから `uninstall.sh` を実行します（ソースからなら `./scripts/uninstall.sh`）。保存したメモと設定は残り、`--delete-data` を付けると、暗号化の鍵も含めて削除します。

コマンドの補完は、Homebrew では自動で入ります。ほかの入れ方では[設定が必要です](docs/usage.ja.md#コマンドを補完する)。

</details>

## はじめかた

1. AI CLI の入力欄で `!m` と打つと、そのタブのメモが開きます。普通のシェルでは `m` です。
2. AI に頼みたいことを書きます。`⌘L` を押すと、その行がチェック項目になります。
3. `⌥⌘↩`（option + command + return）を押すと、上から 1 件ずつ送って実行します。送った項目には、完了の印が付きます。Terminal.app と Warp では送信できないため、クリップボードにコピーします。

> **AI の作業中は、`!m` の代わりに `⌃⌥M`（control + option + M）を押してください。** Claude Code は、作業中に打った `!m` を終わるまで待たせます。`⌃⌥M` なら、すぐに開きます。QuickMemo が起動していないと使えないので、メニューバーの「設定…」で「ログイン時に起動」をオンにしておくと便利です。

## 機能

### タブごとのメモ

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/tabs-ja-dark.png" />
  <img src="docs/images/tabs-ja-light.png" alt="api タブには青いメモ、docs タブには緑のメモが表示されている" width="100%" />
</picture>

同じウインドウで、タブを切り替える前と後の様子です。文章も位置も色も、タブごとに覚えています。ブラウザなど別のアプリに移ると隠れ、ターミナルに戻るとまた現れます。入力中のフォーカスは奪いません。

### AI とのやりとり

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/send-ja-dark.png" />
  <img src="docs/images/send-ja-light.png" alt="⌥⌘↩ で、メモの項目と補足が Claude Code へ送られ、メモには完了の印と「送信しました（残り1件）」が表示される" width="100%" />
</picture>

- **1 件ずつ任せる**: `⌥⌘↩` で、最初の未完了の項目を[補足ごと送って実行](docs/usage.ja.md#指示を1件ずつ送る)します。
- **下書きを渡す**: `⌘↩` で、選んだ文章を入力欄に貼り付けます。何も選んでいなければ、ページ全体を貼り付けます。`⇧⌘↩` なら、そのまま実行します。
- **AI に読んでもらう**: Claude Code に「メモを見て」と頼むと、そのタブのメモを読みます。最初に一度、[スキルを入れてください](docs/usage.ja.md#ai-にメモを読ませる)。

どのキーで送っても、送り先はメモを開いたタブです。見つからないときは、別のタブへは送らず、クリップボードにコピーします。

### Markdown とテーマ

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/view-mode-ja-dark.png" />
  <img src="docs/images/view-mode-ja-light.png" alt="編集モードの Markdown と、⌘E で切り替えた閲覧モード" width="100%" />
</picture>

`⌘E` を押すと、見出しや表を整えた閲覧モードになります。チェックボックスは、どちらのモードでもクリックで切り替えられます。

<img src="docs/images/themes-ja.png" alt="標準、付箋、ホワイトボード、黒板、ドット方眼、情報カード、設計図、ターミナル風の 8 つのテーマ" width="100%" />

テーマは 8 種類あり、紙や板の色と一緒に書体も変わります。メニューバーの「設定…」→「表示」で選べます。

### そのほか

| 目的 | 機能 |
| --- | --- |
| 書く | [1 タブに 5 ページまで](docs/usage.ja.md#ページ色表示)、[テンプレート](docs/usage.ja.md#テンプレート)、[ファイルと画像](docs/usage.ja.md#ファイルと画像を加える)、[ターミナルの出力の取り込み](docs/usage.ja.md#ターミナルの出力を取り込む) |
| 送る | [複数のタブへの一斉送信](docs/usage.ja.md#複数のタブへ同じ文章を送る)、[履歴からの再送](docs/usage.ja.md#送った文章を送り直す) |
| 残す | [保存と復元](docs/saving.ja.md)、[Obsidian などのノートへの追記](docs/saving.ja.md#終わったメモをノートに残す)、[制約と却下案の記録](docs/saving.ja.md#制約と却下案を残す) |
| 隠す | [プライバシーモード](docs/saving.ja.md#画面共有中にメモを隠す)、[AI に見せないメモ](docs/usage.ja.md#ai-に見せたくないメモ) |
| つなぐ | [ほかのツール向けの JSON 出力](docs/usage.ja.md#外部のツールから使う)、[AI の進み具合の表示](docs/usage.ja.md#ai-の進み具合を見る) |

## よく使うキー

| 操作 | キー |
| --- | --- |
| メモを開く | `!m`（AI の作業中は `⌃⌥M`） |
| チェック項目を作る・切り替える | `⌘L` |
| 次の項目を送って実行する | `⌥⌘↩` |
| 貼り付ける / 貼り付けて実行する | `⌘↩` / `⇧⌘↩` |
| 閲覧モードに切り替える | `⌘E` |
| [メモと操作を検索する](docs/usage.ja.md#メモと操作を検索する) | `⇧⌘P` |
| メモを閉じる（内容は残る） | `Esc` |

ほかのキーは、メモで `⌘/` を押すと一覧で見られます。コマンドは[使い方](docs/usage.ja.md)にまとめています。

## 対応ターミナル

| ターミナル | タブごとのメモ | メモからの送信 |
| --- | --- | --- |
| Ghostty、iTerm2、WezTerm、Orca、tmux | 対応 | 元のタブへ直接 |
| Terminal.app | 対応 | クリップボードにコピー |
| Warp（未確認） | アプリ全体で 1 つ | クリップボードにコピー |

AI CLI は、Claude Code、Codex CLI、Antigravity CLI で確認しています。Gemini CLI は未確認です。確認したバージョンや画面分割での動作は、[対応ターミナル](docs/terminals.ja.md)をご覧ください。

## 保存と権限

- **メモは、初期設定では保存しません。** QuickMemo を終了するか Mac を再起動すると消えます。残すには、メニューバーの「設定…」→「保存」で期間を選びます。その間は、送った文章も[送信履歴](docs/saving.ja.md#送信履歴の保存)に残ります。
- **保存したメモは、初期設定では暗号化しません。** Mac に保存するメモと送信履歴は[暗号化できます](docs/saving.ja.md#保存ファイルを暗号化する)が、iCloud Drive へのコピーとノートへの追記はできません。
- **秘密の情報には気を付けてください。** 形式の決まった API キーや秘密鍵を見つけると[保存を止めます](docs/saving.ja.md#秘密の情報を見つけたとき)が、見落とすこともあります。残したくないメモは `!m --no-save` で開いてください。
- **アクセシビリティと入力監視の許可は要りません。** Ghostty、iTerm2、Terminal.app では、タブを見分けて文章を送るときと、[出力を取り込む](docs/usage.ja.md#ターミナルの出力を取り込む)ときに、オートメーションの許可を使います。

メモがいつ消えるか、タブを閉じたときの動作、iCloud Drive については、[メモの保存](docs/saving.ja.md)で説明しています。

## 開発とライセンス

Issue と Pull Request を歓迎します。手順は [CONTRIBUTING.md](CONTRIBUTING.md)、更新履歴は [CHANGELOG.md](CHANGELOG.md) をご覧ください。

Copyright (C) 2026 HR0101. [GNU General Public License v3.0](LICENSE)（`GPL-3.0-only`）で公開しています。0.6.0 までの版は MIT License です。

同梱の書体（[Klee One](https://github.com/fontworks-fonts/Klee)、[Yusei Magic](https://github.com/tanukifont/YuseiMagic)、[Yomogi](https://github.com/satsuyako/YomogiFont)）は、[SIL Open Font License 1.1](Resources/Fonts) で提供されています。
