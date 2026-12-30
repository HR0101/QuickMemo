.PHONY: build test test-shared test-window install package clean icon

build:
	bash scripts/build.sh

test: test-shared test-window

test-shared:
	mkdir -p build
	swiftc -swift-version 6 -framework Foundation \
		Sources/Shared/L10n.swift \
		Sources/Shared/SecretDetector.swift \
		Sources/Shared/IPCProtocol.swift \
		Sources/Shared/IPCSocket.swift \
		Sources/Shared/EditorHelpers.swift \
		Sources/Shared/OutgoingText.swift \
		Sources/Shared/DeletedMemos.swift \
		Sources/Shared/PageMoves.swift \
		Sources/Shared/PageTitles.swift \
		Sources/Shared/PageSearch.swift \
		Sources/Shared/SendHistory.swift \
		Sources/Shared/GlobalHotkey.swift \
		Sources/Shared/MarkdownBlocks.swift \
		Sources/Shared/ChecklistOutline.swift \
		Sources/Shared/PromptProgress.swift \
		Sources/Shared/MemoReport.swift \
		Sources/Shared/Diagnostics.swift \
		Sources/Shared/CLICompletions.swift \
		Sources/Shared/SendQueue.swift \
		Sources/Shared/ChecklistTidy.swift \
		Sources/Shared/MarkdownEditing.swift \
		Sources/Shared/Settings.swift \
		Sources/Shared/MemoCipher.swift \
		Sources/Shared/MemoArchive.swift \
		Sources/Shared/MemoSearch.swift \
		Sources/Shared/Decisions.swift \
		Sources/Shared/NoteArchive.swift \
		Sources/Shared/CloudMemoFolder.swift \
		Sources/Shared/ClosedTabDetector.swift \
		Sources/Shared/ProcessRunner.swift \
		Sources/Shared/PromptTemplates.swift \
		Sources/Shared/GitReader.swift \
		Sources/Shared/GitLocation.swift \
		Sources/Shared/GitState.swift \
		Sources/Shared/TemplateVariables.swift \
		Sources/Shared/TerminalContext.swift \
		Sources/Shared/TmuxPane.swift \
		Sources/Shared/WorkingFolder.swift \
		Sources/Shared/FileReference.swift \
		Sources/Shared/TerminalDelivery.swift \
		Sources/Shared/TerminalOutput.swift \
		Sources/Shared/TmuxCLI.swift \
		Tests/QuickMemoTests.swift \
		-o build/quick-memo-tests
	./build/quick-memo-tests

# アプリの起動処理（main.swift）を除いてまとめ，見えないウインドウで確かめる．
test-window:
	mkdir -p build
	swiftc -swift-version 6 -framework AppKit -framework Carbon -framework SwiftUI -framework ServiceManagement \
		$(wildcard Sources/Shared/*.swift) \
		$(filter-out %/main.swift,$(wildcard Sources/QuickMemoApp/*.swift)) \
		Tests/MemoWindowTests.swift \
		-o build/quick-memo-window-tests
	./build/quick-memo-window-tests

# アイコンの絵（Resources/AppIcon.svg）を変えたときだけ使う．rsvg-convert（brew install librsvg）が必要．
# 小さい画像では，罫線を消して文字を太くする．16 と 32 ピクセルは，macOS 26 が灰色の台に載せて表示するため入れない．
icon:
	rm -rf build/AppIcon.iconset
	mkdir -p build/AppIcon.iconset
	sed -e '/id="rules"/d' -e 's/stroke-width="82"/stroke-width="90"/' Resources/AppIcon.svg > build/AppIcon-small.svg
	rsvg-convert -w 64 -h 64 build/AppIcon-small.svg -o build/AppIcon.iconset/icon_32x32@2x.png
	for size in 128 256 512; do \
		rsvg-convert -w $$size -h $$size Resources/AppIcon.svg -o build/AppIcon.iconset/icon_$${size}x$${size}.png && \
		rsvg-convert -w $$((size * 2)) -h $$((size * 2)) Resources/AppIcon.svg -o build/AppIcon.iconset/icon_$${size}x$${size}@2x.png || exit 1; \
	done
	iconutil -c icns build/AppIcon.iconset -o Resources/AppIcon.icns

install: build
	bash scripts/install.sh

package: test
	bash scripts/package-release.sh

clean:
	rm -rf build bin dist
