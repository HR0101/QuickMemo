.PHONY: build test install package clean

build:
	bash scripts/build.sh

test:
	mkdir -p build
	swiftc -swift-version 6 -framework Foundation \
		Sources/Shared/L10n.swift \
		Sources/Shared/IPCProtocol.swift \
		Sources/Shared/IPCSocket.swift \
		Sources/Shared/EditorHelpers.swift \
		Sources/Shared/ProcessRunner.swift \
		Sources/Shared/TerminalContext.swift \
		Sources/Shared/TerminalDelivery.swift \
		Tests/QuickMemoTests.swift \
		-o build/quick-memo-tests
	./build/quick-memo-tests

install: build
	bash scripts/install.sh

package: test
	bash scripts/package-release.sh

clean:
	rm -rf build bin dist
