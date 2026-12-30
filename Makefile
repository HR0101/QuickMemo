.PHONY: build test test-shared test-window install package clean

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

install: build
	bash scripts/install.sh

package: test
	bash scripts/package-release.sh

clean:
	rm -rf build bin dist
