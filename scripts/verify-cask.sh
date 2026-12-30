#!/usr/bin/env bash
# リリース用アーカイブを一時的な tap から導入し，インストール・起動・更新・アンインストールを検証する．
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [[ $# -ne 2 ]]; then
  echo "Usage: $(basename "$0") <version> <release-zip>" >&2
  exit 2
fi
VERSION="$1"
ZIP_PATH="$(cd "$(dirname "$2")" && pwd)/$(basename "$2")"

# 更新元として使う，実在しない古いバージョン番号．
OLD_VERSION="0.0.1"
TAP="quickmemo-verify/local"
CASK="$TAP/quickmemo"
WORK_DIR="$(mktemp -d)"
APP_DIR="$WORK_DIR/Applications"
BREW_BIN="$(brew --prefix)/bin"
COMMANDS=(quick-memo memo m)
USER_FILES=(
  "$HOME/Library/Application Support/QuickMemo"
  "$HOME/Library/Preferences/io.github.hr0101.quickmemo.plist"
)

export HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_CLEANUP=1 HOMEBREW_NO_ENV_HINTS=1
export HOMEBREW_CASK_OPTS="--appdir=$APP_DIR"

fail() {
  echo "FAIL: $1" >&2
  exit 1
}

# 既存の環境を壊さないよう，使用中の QuickMemo や同名のコマンドがあれば何もせず終了する．
if pgrep -xq QuickMemo; then fail "QuickMemo is running; quit it first"; fi
if brew list --cask quickmemo >/dev/null 2>&1; then fail "the quickmemo cask is already installed"; fi
for name in "${COMMANDS[@]}"; do
  if [[ -e "$BREW_BIN/$name" || -L "$BREW_BIN/$name" ]]; then fail "$BREW_BIN/$name already exists"; fi
done

# --zap は設定，保存したメモ，テンプレートも削除するため，それらがない環境（CI など）でだけ検証する．
UNINSTALL_OPTIONS=(--cask --zap)
for path in "${USER_FILES[@]}"; do
  if [[ -e "$path" ]]; then UNINSTALL_OPTIONS=(--cask); fi
done

cleanup() {
  "$BREW_BIN/quick-memo" -q >/dev/null 2>&1 || true
  brew uninstall --cask --force "$CASK" >/dev/null 2>&1 || true
  brew untap "$TAP" >/dev/null 2>&1 || true
  # この検証でダウンロードキャッシュに入ったアーカイブを，リンクと実体の両方とも消す．
  local cached
  for cached in "$(brew --cache)/Cask/quickmemo--$OLD_VERSION.zip" "$(brew --cache)/Cask/quickmemo--$VERSION.zip"; do
    if [[ -L "$cached" ]]; then rm -f "$(cd "$(dirname "$cached")" && realpath "$(readlink "$cached")")" "$cached"; fi
  done
  rm -rf "$WORK_DIR"
}
trap cleanup EXIT

# ターミナルのタブ検出（オートメーションの許可が必要）を使わずに CLI を実行する．
run_memo() {
  env TERM_PROGRAM=quickmemo-verify "$BREW_BIN/$1" "${@:2}"
}

# brew upgrade は終了させたアプリを Bundle ID で開き直すため，build/ や dist/ にある別の QuickMemo が
# 起動することがある．導入したアプリ自体を検証できるよう，いったん終了させる．
quit_running_app() {
  local attempt
  for attempt in {1..25}; do
    pgrep -xq QuickMemo || return 0
    run_memo quick-memo -q || true
    sleep 0.2
  done
  fail "QuickMemo did not quit"
}

# 隔離属性が付いたまま実行すると Gatekeeper に強制終了されるため，先に解除する．
check_launch() {
  xattr -dr com.apple.quarantine "$APP_DIR/QuickMemo.app" "$(brew --caskroom)/quickmemo"
  quit_running_app
  run_memo quick-memo --no-focus "cask check"
  [[ "$(run_memo memo -p)" == "cask check" ]] || fail "memo text was not stored"
  pgrep -f "$APP_DIR/QuickMemo.app/Contents/MacOS/QuickMemo" >/dev/null || fail "the installed app is not the one running"
}

brew tap-new --no-git "$TAP" >/dev/null
CASK_DIR="$(brew --repository "$TAP")/Casks"
mkdir -p "$CASK_DIR" "$APP_DIR"

echo "==> Install"
ditto -x -k "$ZIP_PATH" "$WORK_DIR/old"
mv "$WORK_DIR/old/QuickMemo-v${VERSION}-macos-universal" "$WORK_DIR/old/QuickMemo-v${OLD_VERSION}-macos-universal"
OLD_ZIP="$WORK_DIR/old.zip"
ditto -c -k --sequesterRsrc --keepParent "$WORK_DIR/old/QuickMemo-v${OLD_VERSION}-macos-universal" "$OLD_ZIP"
QUICKMEMO_CASK_URL="file://$OLD_ZIP" "$ROOT_DIR/scripts/generate-cask.sh" "$OLD_VERSION" "$OLD_ZIP" "$CASK_DIR/quickmemo.rb"
brew install --cask "$CASK"
[[ -d "$APP_DIR/QuickMemo.app" ]] || fail "QuickMemo.app was not installed"
for name in "${COMMANDS[@]}"; do
  [[ -x "$BREW_BIN/$name" ]] || fail "$name was not linked"
done
COMPLETIONS=(
  etc/bash_completion.d/quick-memo
  share/fish/vendor_completions.d/quick-memo.fish
  share/fish/vendor_completions.d/m.fish
  share/zsh/site-functions/_quick-memo
)
for file in "${COMPLETIONS[@]}"; do
  [[ -s "$(brew --prefix)/$file" ]] || fail "the completion $file was not linked"
done

echo "==> Launch"
check_launch

echo "==> Upgrade"
QUICKMEMO_CASK_URL="file://$ZIP_PATH" "$ROOT_DIR/scripts/generate-cask.sh" "$VERSION" "$ZIP_PATH" "$CASK_DIR/quickmemo.rb"
brew upgrade --cask "$CASK"
brew list --cask --versions quickmemo | grep -Fq "$VERSION" || fail "the cask was not upgraded to $VERSION"
check_launch
[[ "$(run_memo m --version)" == "quick-memo $VERSION" ]] || fail "unexpected CLI version"

echo "==> Uninstall"
brew uninstall "${UNINSTALL_OPTIONS[@]}" "$CASK"
[[ ! -e "$APP_DIR/QuickMemo.app" ]] || fail "QuickMemo.app was left behind"
for name in "${COMMANDS[@]}"; do
  [[ ! -L "$BREW_BIN/$name" ]] || fail "$name was left behind"
done
for file in "${COMPLETIONS[@]}"; do
  [[ ! -L "$(brew --prefix)/$file" ]] || fail "the completion $file was left behind"
done
if pgrep -f "$APP_DIR/QuickMemo.app" >/dev/null; then fail "QuickMemo is still running after uninstall"; fi

echo "Cask verification passed."
