#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [[ -f "$SCRIPT_DIR/../Sources/Shared/IPCProtocol.swift" ]]; then
  ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
  IS_REPO=1
else
  ROOT_DIR="$SCRIPT_DIR"
  IS_REPO=0
fi

INSTALL_DIR="${INSTALL_DIR:-$HOME/.local/bin}"
APP_DIR="${APP_DIR:-$HOME/Applications}"
CREATE_SHORT_ALIAS=1
COPY_TO_APPLICATIONS=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --install-dir)
      INSTALL_DIR="$2"
      shift 2
      ;;
    --app-dir)
      APP_DIR="$2"
      COPY_TO_APPLICATIONS=1
      shift 2
      ;;
    --copy-app)
      COPY_TO_APPLICATIONS=1
      shift
      ;;
    --no-short-alias)
      CREATE_SHORT_ALIAS=0
      shift
      ;;
    -h|--help)
      cat <<EOF
Usage: $(basename "$0") [options]

Options:
  --install-dir <dir>   CLI install directory (default: ~/.local/bin)
  --app-dir <dir>       Copy QuickMemo.app to <dir> (default: ~/Applications for release archives)
  --copy-app            Also copy QuickMemo.app & CLI binary instead of symlinking repo build
  --no-short-alias      Do not create the single-letter 'm' alias (installs quick-memo & memo only)
EOF
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 2
      ;;
  esac
done

mkdir -p "$INSTALL_DIR"

if [[ "$IS_REPO" -eq 1 ]]; then
  SOURCE_BIN="$ROOT_DIR/bin/quick-memo"
  SOURCE_APP="$ROOT_DIR/build/QuickMemo.app"
  if [[ ! -x "$SOURCE_BIN" || ! -d "$SOURCE_APP" ]]; then
    "$ROOT_DIR/scripts/build.sh"
  fi
else
  SOURCE_BIN="$ROOT_DIR/bin/quick-memo"
  SOURCE_APP="$ROOT_DIR/QuickMemo.app"
  COPY_TO_APPLICATIONS=1
fi

if [[ "$COPY_TO_APPLICATIONS" -eq 1 ]]; then
  mkdir -p "$APP_DIR"
  rm -rf "$APP_DIR/QuickMemo.app"
  cp -R "$SOURCE_APP" "$APP_DIR/QuickMemo.app"
  cp "$SOURCE_BIN" "$INSTALL_DIR/quick-memo"
  chmod +x "$INSTALL_DIR/quick-memo"
  TARGET_BIN="$INSTALL_DIR/quick-memo"
  echo "Installed App: $APP_DIR/QuickMemo.app"
  echo "Installed CLI: $INSTALL_DIR/quick-memo"
else
  TARGET_BIN="$SOURCE_BIN"
  ln -sfn "$TARGET_BIN" "$INSTALL_DIR/quick-memo"
  echo "Linked: $INSTALL_DIR/quick-memo -> $TARGET_BIN"
fi

link_alias() {
  local name="$1"
  local dest="$INSTALL_DIR/$name"
  if [[ -L "$dest" ]]; then
    local existing
    existing="$(readlink "$dest" || true)"
    if [[ "$existing" == "$TARGET_BIN" ]]; then
      echo "Already linked: $dest -> $TARGET_BIN"
      return 0
    fi
  fi
  if [[ -e "$dest" && ! -L "$dest" ]]; then
    echo "Skipping $dest (existing non-symlink file preserved)" >&2
    return 0
  fi
  ln -sfn "$TARGET_BIN" "$dest"
  echo "Linked: $dest -> $TARGET_BIN"
}

link_alias "memo"
if [[ "$CREATE_SHORT_ALIAS" -eq 1 ]]; then
  link_alias "m"
fi

# 2 か所に入れると，PATH の順番によって古い版が動くことがある．
for other in /opt/homebrew/bin/quick-memo /usr/local/bin/quick-memo; do
  if [[ -e "$other" && "$(dirname "$other")" != "$INSTALL_DIR" ]]; then
    echo ""
    echo "Warning: another quick-memo is installed at $other."
    echo "Remove one of them (for Homebrew: brew uninstall --cask quickmemo)."
  fi
done

if [[ ":$PATH:" != *":$INSTALL_DIR:"* ]]; then
  echo ""
  echo "Note: $INSTALL_DIR is not currently in your PATH."
  echo "Add this line to ~/.zshrc:"
  echo "  export PATH=\"$INSTALL_DIR:\$PATH\""
fi

echo ""
echo "Installation complete. Try running in your terminal or AI CLI:"
echo "  !memo"
if [[ "$CREATE_SHORT_ALIAS" -eq 1 ]]; then
  echo "  !m"
fi
echo "  !memo check API response types"
