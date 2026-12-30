<div align="center">

# QuickMemo

**ターミナルのタブごとに、専用のメモを。**

Claude Code・Codex CLI・Antigravity CLI の横に置ける、macOS 用のメモアプリです。

[English](README.md) · [日本語](README.ja.md)

[![CI](https://github.com/HR0101/QuickMemo/actions/workflows/ci.yml/badge.svg)](https://github.com/HR0101/QuickMemo/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/HR0101/QuickMemo?color=0A84FF)](https://github.com/HR0101/QuickMemo/releases)
[![macOS 13+](https://img.shields.io/badge/macOS-13%2B-0A84FF)](#インストール)
[![License: GPL v3](https://img.shields.io/badge/License-GPLv3-0A84FF)](LICENSE)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/demo-ja-dark.gif" />
  <img src="docs/images/demo-ja-light.gif" alt="!m でメモを開き、チェックを付け、タブを切り替えるとメモも入れ替わる。選んだ文章を ⌘↩ でターミナルへ送る" width="100%" />
</picture>

<sub>メモは実際の画面、ターミナルは簡略化したイラストです。</sub>

</div>

## インストール

```bash
brew install --cask HR0101/tap/quickmemo
```

有料の Apple Developer ID で署名していないため、そのままでは macOS にブロックされます。配布元を確認したうえで、**インストール後に表示される `xattr` コマンド**を実行してください。更新のたびに必要です。

次に、AI CLI の入力欄で `!m` と打つと、そのタブのメモが開きます。普通のシェルでは `m` です。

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

## できること

### タブを移ると、メモも入れ替わる

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/tabs-ja-dark.png" />
  <img src="docs/images/tabs-ja-light.png" alt="api タブには青いメモ、docs タブには緑のメモが表示されている" width="100%" />
</picture>

同じウインドウで、タブを切り替える前と後の様子です。タブごとに別のメモを持ち、内容も位置も色も覚えています。ブラウザなど別のアプリに移ると隠れ、ターミナルに戻るとまた現れます。入力中のフォーカスは奪いません。

### チェックリストで、作業を見失わない

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/view-mode-ja-dark.png" />
  <img src="docs/images/view-mode-ja-light.png" alt="編集モードの Markdown と、⌘E で切り替えた閲覧モード" width="100%" />
</picture>

`⌘L` でチェック項目を作り、クリックで完了にします。`⌘E` を押すと、見出し・表・チェックボックスを整えた閲覧モードになります。

### 下書きを、そのまま AI へ

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/send-ja-dark.png" />
  <img src="docs/images/send-ja-light.png" alt="メモで選んだ文章だけが、⌘↩ で Claude Code の入力欄に入る" width="100%" />
</picture>

`⌘↩` で、メモを開いた**元のタブ**の入力欄に貼り付けます。文字を選んでいればその部分だけ、選んでいなければページ全体を送ります。`⇧⌘↩` なら Enter まで押します。元のタブが見つからないときは、別のタブへは送らず、クリップボードにコピーします。

### 見た目を、好みの紙に変える

<img src="docs/images/themes-ja.png" alt="標準、付箋、ホワイトボード、黒板、ドット方眼、情報カード、設計図、ターミナル風の 8 つのテーマ" width="100%" />

紙や板の色だけでなく、文字の書体もテーマに合わせて変わります。メニューバーの「設定…」→「表示」で選べます。

### ほかにも

- **[1 タブに 5 ページまで](docs/usage.ja.md#ページ色表示)**: 調査メモと下書きを分けられます。6 色の色分け、折りたたみ、半透明にも対応します。
- **[プロンプトのテンプレート](docs/usage.ja.md#テンプレート)**: よく使う指示を保存して、すぐに呼び出せます。
- **[Obsidian やフォルダへの追記](docs/saving.ja.md#終わったメモをノートに残す)**: 終わったメモを、今日のノートに残せます。
- **[制約と却下案の記録](docs/saving.ja.md#制約と却下案を残す)**: 決めたことをリポジトリごとに残し、次の指示に添えられます。
- **[AI にメモを読ませる](docs/usage.ja.md#ai-にメモを読ませる)**: Claude Code に「メモを見て」と頼むと、そのタブのメモを読みます。見せたくないメモは除けます。
- **[プライバシーモード](docs/saving.ja.md#画面共有中にメモを隠す)**: 画面共有の前に、すべてのメモを一度に隠せます。

## 基本の使い方

| 操作 | 方法 |
| --- | --- |
| メモを開く | `!m` |
| **AI の作業中にメモを開く** | **`⌃⌥M`** |
| 文章を追記して開く | `!m APIのエラー型を確認` |
| 元のタブへ貼り付ける / 貼り付けて送信する | `⌘↩` / `⇧⌘↩` |
| 未完了のチェック項目を [1 件ずつ送信する](docs/usage.ja.md#指示を1件ずつ送る) | `⌥⌘↩` |
| [複数のタブへ同じ文章を送る](docs/usage.ja.md#複数のタブへ同じ文章を送る) | メモの「⋯」 |
| チェック項目を作る・切り替える | `⌘L` またはクリック |
| 閲覧モードに切り替える | `⌘E` |
| ページを追加する | `⌘T` |
| メモを閉じる（内容は残る） | `Esc` |
| ページを消す（`⌘Z` で戻せる） | `⌘K` |
| 消したメモやページを戻す | `⇧⌘T` |
| [メモと操作を検索する](docs/usage.ja.md#メモと操作を検索する) | `⇧⌘P` |
| [送った文章を探して送り直す](docs/usage.ja.md#送った文章を送り直す) | `⌘Y` |
| [ターミナルの出力を取り込む](docs/usage.ja.md#ターミナルの出力を取り込む) | `⇧⌘I` |

> **AI の作業中は `⌃⌥M` を使ってください。** Claude Code は作業中に入力した `!m` を順番待ちにし、作業が終わってから実行します。`⌃⌥M` は入力欄を通らないため、すぐに開きます。QuickMemo が起動している必要があるので、メニューバーの「設定…」で「ログイン時に起動」をオンにするか、最初に一度 `!m` を実行しておいてください。

メモで `⌘/` を押すと、ショートカットの一覧を表示します。すべてのコマンドは[使い方](docs/usage.ja.md)にあります。

## 対応ターミナル

| ターミナル | タブごとのメモ | `⌘↩` での送信 |
| --- | --- | --- |
| Ghostty、iTerm2、WezTerm、Orca、tmux | 対応 | 元のタブへ直接貼り付け |
| Terminal.app | 対応 | クリップボードにコピー |
| Warp（未確認） | アプリ全体で 1 つ | クリップボードにコピー |

`!m` は Claude Code、Codex CLI、Antigravity CLI で動作を確認しています。Gemini CLI は未確認です。画面分割や tmux での動作、確認したバージョンは[対応ターミナル](docs/terminals.ja.md)をご覧ください。

## 知っておいてほしいこと

- **メモは、初期設定では保存されません。** QuickMemo を終了するか Mac を再起動すると消えます。残したいときは、メニューバーの「設定…」→「保存」で期間（1 日から「ずっと保存」まで）を選んでください。その間は、ターミナルへ送った文章も[送信履歴](docs/saving.ja.md#送信履歴の保存)に残ります。
- **保存したメモは、初期設定では暗号化されません。** Mac に保存するメモと送信履歴は、設定で[暗号化できます](docs/saving.ja.md#保存ファイルを暗号化する)。iCloud Drive へのコピーとノートへの追記は、暗号化できません。形式が決まっている API キーや秘密鍵を見つけると、そのメモの[保存を自動で止めます](docs/saving.ja.md#秘密の情報を見つけたとき)が、すべては見つけられません。確実に残したくないメモには `!m --no-save` を使ってください。
- **アクセシビリティと入力監視の許可は不要です。** Ghostty、iTerm2、Terminal.app では、タブを見分けて文章を送るときと、[出力を取り込む](docs/usage.ja.md#ターミナルの出力を取り込む)ときに、オートメーションの許可を使います。

メモがいつ消えるか、タブを閉じたときの動作、iCloud Drive については[メモの保存](docs/saving.ja.md)にまとめています。

## 開発とライセンス

Issue と Pull Request を歓迎します。手順は [CONTRIBUTING.md](CONTRIBUTING.md)、更新履歴は [CHANGELOG.md](CHANGELOG.md) をご覧ください。

Copyright (C) 2026 HR0101. [GNU General Public License v3.0](LICENSE)（`GPL-3.0-only`）で公開しています。0.6.0 までの版は MIT License です。

同梱の書体（[Klee One](https://github.com/fontworks-fonts/Klee)、[Yusei Magic](https://github.com/tanukifont/YuseiMagic)、[Yomogi](https://github.com/satsuyako/YomogiFont)）は、[SIL Open Font License 1.1](Resources/Fonts) で提供されています。
