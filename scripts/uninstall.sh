#!/usr/bin/env bash
# install.sh で入れた QuickMemo を取り除く．Homebrew で入れたものには使わない．
set -euo pipefail

INSTALL_DIR="${INSTALL_DIR:-$HOME/.local/bin}"
APP_DIR="${APP_DIR:-$HOME/Applications}"
BUNDLE_ID="io.github.hr0101.quickmemo"
DATA_DIR="$HOME/Library/Application Support/QuickMemo"
DELETE_DATA=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --install-dir)
      INSTALL_DIR="$2"
      shift 2
      ;;
    --app-dir)
      APP_DIR="$2"
      shift 2
      ;;
    --delete-data)
      DELETE_DATA=1
      shift
      ;;
    -h|--help)
      cat <<EOF
Usage: $(basename "$0") [options]

Removes the quick-memo, memo, and m commands and QuickMemo.app installed by install.sh.
Saved memos, templates, and settings are kept unless you add --delete-data.

Options:
  --install-dir <dir>   Where the commands are (default: ~/.local/bin)
  --app-dir <dir>       Where QuickMemo.app is (default: ~/Applications)
  --delete-data         Also delete saved memos, templates, the send history,
                        recorded constraints and dead-ends, settings, and the
                        encryption key in the keychain
EOF
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 2
      ;;
  esac
done

APP="$APP_DIR/QuickMemo.app"

is_quickmemo_app() {
  [[ -d "$1" && ! -L "$1" ]] || return 1
  [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$1/Contents/Info.plist" 2>/dev/null)" == "$BUNDLE_ID" ]]
}

# 同じ名前の別のコマンドを消さないよう，QuickMemo のものかどうかを中身で確かめる．
is_quickmemo_command() {
  [[ -f "$1" ]] && LC_ALL=C grep -q "QuickMemo" "$1"
}

# 終了するとメモが消えることがあるため，利用者が確かめてから終了できるようにする．
# 保存したメモを消すときは，別の場所の QuickMemo が書き戻さないよう，それも終了してもらう．
is_running() {
  local executables
  executables="$(ps -axo comm=)"
  if [[ "$DELETE_DATA" -eq 1 ]]; then
    grep -q '/QuickMemo\.app/Contents/MacOS/QuickMemo$' <<< "$executables"
  else
    grep -Fxq "$APP/Contents/MacOS/QuickMemo" <<< "$executables"
  fi
}
if is_running; then
  echo "QuickMemo is running. Export the memos you need, quit it from the menu bar, then run this again." >&2
  exit 1
fi

removed=0
remove_command() {
  local path="$INSTALL_DIR/$1"
  if [[ -L "$path" ]]; then
    # リンク先が先に消えていても，名前で見分けられる．
    if [[ "$(basename "$(readlink "$path")")" != "quick-memo" ]]; then
      echo "Skipping $path (not a link to QuickMemo)" >&2
      return 0
    fi
  elif [[ ! -e "$path" ]]; then
    return 0
  elif [[ "$1" != "quick-memo" ]] || ! is_quickmemo_command "$path"; then
    echo "Skipping $path (not installed by QuickMemo)" >&2
    return 0
  fi
  rm -f "$path"
  echo "Removed: $path"
  removed=1
}

for name in m memo quick-memo; do remove_command "$name"; done

if is_quickmemo_app "$APP"; then
  rm -rf "$APP"
  echo "Removed: $APP"
  removed=1
fi

if [[ "$DELETE_DATA" -eq 1 ]]; then
  if [[ -d "$DATA_DIR" ]]; then
    rm -rf "$DATA_DIR"
    echo "Deleted: $DATA_DIR"
  fi
  if defaults delete "$BUNDLE_ID" 2>/dev/null; then echo "Deleted: settings"; fi
  # メモの暗号化をオンにしたときだけある．
  if security delete-generic-password -s "$BUNDLE_ID" -a memo-encryption-key >/dev/null 2>&1; then
    echo "Deleted: encryption key in the keychain"
  fi
  echo "Copies in iCloud Drive and your note folder are kept."
elif [[ -d "$DATA_DIR" ]]; then
  echo "Kept: $DATA_DIR (use --delete-data to delete it and the settings)"
fi

if [[ "$removed" -eq 0 ]]; then
  echo "Nothing to remove in $INSTALL_DIR and $APP_DIR."
fi
