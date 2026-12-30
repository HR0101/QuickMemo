#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/QuickMemo.app"
APP_CONTENTS="$APP_BUNDLE/Contents"
APP_MACOS="$APP_CONTENTS/MacOS"
APP_RESOURCES="$APP_CONTENTS/Resources"
BIN_DIR="$ROOT_DIR/bin"
ARCHS="${ARCHS:-universal}"
# 配布用に署名するときだけ，Developer ID Application 証明書の名前を指定する．指定しなければアドホック署名にする．
CODESIGN_IDENTITY="${CODESIGN_IDENTITY:--}"

mkdir -p "$APP_MACOS" "$APP_RESOURCES" "$BIN_DIR"

APP_SOURCES=(
  "$ROOT_DIR/Sources/Shared/L10n.swift"
  "$ROOT_DIR/Sources/Shared/SecretDetector.swift"
  "$ROOT_DIR/Sources/Shared/IPCProtocol.swift"
  "$ROOT_DIR/Sources/Shared/IPCSocket.swift"
  "$ROOT_DIR/Sources/Shared/Settings.swift"
  "$ROOT_DIR/Sources/Shared/MemoCipher.swift"
  "$ROOT_DIR/Sources/Shared/MemoArchive.swift"
  "$ROOT_DIR/Sources/Shared/MemoSearch.swift"
  "$ROOT_DIR/Sources/Shared/Decisions.swift"
  "$ROOT_DIR/Sources/Shared/NoteArchive.swift"
  "$ROOT_DIR/Sources/Shared/CloudMemoFolder.swift"
  "$ROOT_DIR/Sources/Shared/ClosedTabDetector.swift"
  "$ROOT_DIR/Sources/Shared/PromptTemplates.swift"
  "$ROOT_DIR/Sources/Shared/GitReader.swift"
  "$ROOT_DIR/Sources/Shared/GitLocation.swift"
  "$ROOT_DIR/Sources/Shared/GitState.swift"
  "$ROOT_DIR/Sources/Shared/TemplateVariables.swift"
  "$ROOT_DIR/Sources/Shared/EditorHelpers.swift"
  "$ROOT_DIR/Sources/Shared/OutgoingText.swift"
  "$ROOT_DIR/Sources/Shared/DeletedMemos.swift"
  "$ROOT_DIR/Sources/Shared/PageMoves.swift"
  "$ROOT_DIR/Sources/Shared/PageTitles.swift"
  "$ROOT_DIR/Sources/Shared/PageSearch.swift"
  "$ROOT_DIR/Sources/Shared/SendHistory.swift"
  "$ROOT_DIR/Sources/Shared/GlobalHotkey.swift"
  "$ROOT_DIR/Sources/Shared/MarkdownBlocks.swift"
  "$ROOT_DIR/Sources/Shared/ChecklistOutline.swift"
  "$ROOT_DIR/Sources/Shared/PromptProgress.swift"
  "$ROOT_DIR/Sources/Shared/MemoReport.swift"
  "$ROOT_DIR/Sources/Shared/Diagnostics.swift"
  "$ROOT_DIR/Sources/Shared/CLICompletions.swift"
  "$ROOT_DIR/Sources/Shared/SendQueue.swift"
  "$ROOT_DIR/Sources/Shared/ChecklistTidy.swift"
  "$ROOT_DIR/Sources/Shared/MarkdownEditing.swift"
  "$ROOT_DIR/Sources/Shared/ProcessRunner.swift"
  "$ROOT_DIR/Sources/Shared/TerminalContext.swift"
  "$ROOT_DIR/Sources/Shared/TmuxPane.swift"
  "$ROOT_DIR/Sources/Shared/WorkingFolder.swift"
  "$ROOT_DIR/Sources/Shared/FileReference.swift"
  "$ROOT_DIR/Sources/Shared/TerminalDelivery.swift"
  "$ROOT_DIR/Sources/Shared/TerminalOutput.swift"
  "$ROOT_DIR/Sources/Shared/TmuxCLI.swift"
  "$ROOT_DIR/Sources/QuickMemoApp/AppPreferences.swift"
  "$ROOT_DIR/Sources/QuickMemoApp/GlobalHotkeyManager.swift"
  "$ROOT_DIR/Sources/QuickMemoApp/HotkeyRecorder.swift"
  "$ROOT_DIR/Sources/QuickMemoApp/LockObserver.swift"
  "$ROOT_DIR/Sources/QuickMemoApp/MemoTheme.swift"
  "$ROOT_DIR/Sources/QuickMemoApp/MarkdownHighlighter.swift"
  "$ROOT_DIR/Sources/QuickMemoApp/CodeBlockHeader.swift"
  "$ROOT_DIR/Sources/QuickMemoApp/MarkdownPreview.swift"
  "$ROOT_DIR/Sources/QuickMemoApp/TerminalClipboard.swift"
  "$ROOT_DIR/Sources/QuickMemoApp/AutomationAccess.swift"
  "$ROOT_DIR/Sources/QuickMemoApp/TmuxWorker.swift"
  "$ROOT_DIR/Sources/QuickMemoApp/TerminalContextWatcher.swift"
  "$ROOT_DIR/Sources/QuickMemoApp/SendWarning.swift"
  "$ROOT_DIR/Sources/QuickMemoApp/BroadcastPrompt.swift"
  "$ROOT_DIR/Sources/QuickMemoApp/CheckboxList.swift"
  "$ROOT_DIR/Sources/QuickMemoApp/DecisionKeeper.swift"
  "$ROOT_DIR/Sources/QuickMemoApp/PageOverflowPrompt.swift"
  "$ROOT_DIR/Sources/QuickMemoApp/TabNamePrompt.swift"
  "$ROOT_DIR/Sources/QuickMemoApp/CommandPalette.swift"
  "$ROOT_DIR/Sources/QuickMemoApp/MemoWindowController.swift"
  "$ROOT_DIR/Sources/QuickMemoApp/MainMenu.swift"
  "$ROOT_DIR/Sources/QuickMemoApp/MemoSaver.swift"
  "$ROOT_DIR/Sources/QuickMemoApp/SentStateTracker.swift"
  "$ROOT_DIR/Sources/QuickMemoApp/NoteArchiver.swift"
  "$ROOT_DIR/Sources/QuickMemoApp/StatusSubmenus.swift"
  "$ROOT_DIR/Sources/QuickMemoApp/SettingsWindow.swift"
  "$ROOT_DIR/Sources/QuickMemoApp/main.swift"
)

CLI_SOURCES=(
  "$ROOT_DIR/Sources/Shared/L10n.swift"
  "$ROOT_DIR/Sources/Shared/SecretDetector.swift"
  "$ROOT_DIR/Sources/Shared/IPCProtocol.swift"
  "$ROOT_DIR/Sources/Shared/IPCSocket.swift"
  "$ROOT_DIR/Sources/Shared/EditorHelpers.swift"
  "$ROOT_DIR/Sources/Shared/GlobalHotkey.swift"
  "$ROOT_DIR/Sources/Shared/Settings.swift"
  "$ROOT_DIR/Sources/Shared/MemoCipher.swift"
  "$ROOT_DIR/Sources/Shared/MemoArchive.swift"
  "$ROOT_DIR/Sources/Shared/MemoSearch.swift"
  "$ROOT_DIR/Sources/Shared/MarkdownBlocks.swift"
  "$ROOT_DIR/Sources/Shared/ChecklistOutline.swift"
  "$ROOT_DIR/Sources/Shared/PromptProgress.swift"
  "$ROOT_DIR/Sources/Shared/MemoReport.swift"
  "$ROOT_DIR/Sources/Shared/Diagnostics.swift"
  "$ROOT_DIR/Sources/Shared/CLICompletions.swift"
  "$ROOT_DIR/Sources/Shared/PromptTemplates.swift"
  "$ROOT_DIR/Sources/Shared/GitReader.swift"
  "$ROOT_DIR/Sources/Shared/GitLocation.swift"
  "$ROOT_DIR/Sources/Shared/GitState.swift"
  "$ROOT_DIR/Sources/Shared/TemplateVariables.swift"
  "$ROOT_DIR/Sources/Shared/ProcessRunner.swift"
  "$ROOT_DIR/Sources/Shared/TerminalContext.swift"
  "$ROOT_DIR/Sources/Shared/TmuxPane.swift"
  "$ROOT_DIR/Sources/QuickMemoCLI/Doctor.swift"
  "$ROOT_DIR/Sources/QuickMemoCLI/main.swift"
)

compile_app_slice() {
  local target="$1"
  local out="$2"
  swiftc \
    -O \
    -swift-version 6 \
    -target "$target" \
    -framework AppKit \
    -framework Carbon \
    -framework CoreGraphics \
    -framework Foundation \
    -framework ServiceManagement \
    -framework SwiftUI \
    -framework UniformTypeIdentifiers \
    "${APP_SOURCES[@]}" \
    -o "$out"
}

compile_cli_slice() {
  local target="$1"
  local out="$2"
  swiftc \
    -O \
    -swift-version 6 \
    -target "$target" \
    -framework Foundation \
    -framework Security \
    "${CLI_SOURCES[@]}" \
    -o "$out"
}

echo "Building QuickMemo.app ($ARCHS)..."
if [[ "$ARCHS" == "universal" ]]; then
  compile_app_slice "arm64-apple-macosx13.0" "$BUILD_DIR/QuickMemo-arm64"
  compile_app_slice "x86_64-apple-macosx13.0" "$BUILD_DIR/QuickMemo-x86_64"
  lipo -create "$BUILD_DIR/QuickMemo-arm64" "$BUILD_DIR/QuickMemo-x86_64" -output "$APP_MACOS/QuickMemo"
  rm -f "$BUILD_DIR/QuickMemo-arm64" "$BUILD_DIR/QuickMemo-x86_64"
else
  HOST_ARCH="$(uname -m)"
  compile_app_slice "${HOST_ARCH}-apple-macosx13.0" "$APP_MACOS/QuickMemo"
fi

cp "$ROOT_DIR/Resources/Info.plist" "$APP_CONTENTS/Info.plist"
rm -rf "$APP_RESOURCES/en.lproj" "$APP_RESOURCES/ja.lproj" "$APP_RESOURCES/Fonts"
cp -R "$ROOT_DIR/Resources/en.lproj" "$APP_RESOURCES/en.lproj"
cp -R "$ROOT_DIR/Resources/ja.lproj" "$APP_RESOURCES/ja.lproj"
cp "$ROOT_DIR/Resources/AppIcon.icns" "$APP_RESOURCES/AppIcon.icns"
# テーマの書体と，そのライセンス文．
cp -R "$ROOT_DIR/Resources/Fonts" "$APP_RESOURCES/Fonts"

echo "Building quick-memo CLI ($ARCHS)..."
if [[ "$ARCHS" == "universal" ]]; then
  compile_cli_slice "arm64-apple-macosx13.0" "$BUILD_DIR/quick-memo-arm64"
  compile_cli_slice "x86_64-apple-macosx13.0" "$BUILD_DIR/quick-memo-x86_64"
  lipo -create "$BUILD_DIR/quick-memo-arm64" "$BUILD_DIR/quick-memo-x86_64" -output "$BIN_DIR/quick-memo"
  rm -f "$BUILD_DIR/quick-memo-arm64" "$BUILD_DIR/quick-memo-x86_64"
else
  HOST_ARCH="$(uname -m)"
  compile_cli_slice "${HOST_ARCH}-apple-macosx13.0" "$BIN_DIR/quick-memo"
fi

chmod +x "$APP_MACOS/QuickMemo" "$BIN_DIR/quick-memo"

if [[ "$CODESIGN_IDENTITY" == "-" ]]; then
  codesign --force --deep --sign - "$APP_BUNDLE" >/dev/null 2>&1 || true
else
  # 公証には Hardened Runtime とタイムスタンプが必要．ターミナルを操作するための権限も付ける．
  codesign --force --options runtime --timestamp --sign "$CODESIGN_IDENTITY" \
    --identifier io.github.hr0101.quickmemo.cli "$BIN_DIR/quick-memo"
  codesign --force --options runtime --timestamp --sign "$CODESIGN_IDENTITY" \
    --entitlements "$ROOT_DIR/Resources/QuickMemo.entitlements" "$APP_BUNDLE"
  codesign --verify --strict --verbose=2 "$APP_BUNDLE" "$BIN_DIR/quick-memo"
fi

echo "Build complete:"
echo "  App: $APP_BUNDLE ($(lipo -archs "$APP_MACOS/QuickMemo"))"
echo "  CLI: $BIN_DIR/quick-memo ($(lipo -archs "$BIN_DIR/quick-memo"))"
