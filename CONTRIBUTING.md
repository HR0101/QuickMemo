# Contributing to QuickMemo

Thank you for your interest in contributing to QuickMemo!

## Requirements

- macOS 13.0 or later
- Xcode Command Line Tools (`swiftc` with Swift 6 support)

## Development Workflow

```bash
# Run unit & IPC socket tests
make test

# Build Universal Binary (arm64 + x86_64)
make build

# Build native architecture only for faster local iteration
ARCHS=native make build

# Link CLI commands to ~/.local/bin
make install

# Build distributable release zip
make package
```

## Code Guidelines

- Keep `Sources/Shared/` free of `AppKit` dependencies so core parsing, session logic, and IPC remain unit-testable with `Foundation` alone.
- Compile cleanly under `-swift-version 6` with zero warnings.
- Update or add assertions in `Tests/QuickMemoTests.swift` for any changes to CLI parsing, editor helpers, IPC, or session behavior.
- Update or add assertions in `Tests/MemoWindowTests.swift` for changes to the memo window or to saving. These tests use an invisible window and never touch your settings, clipboard, or keychain.
- Use `L10n.tr(ja: ..., en: ...)` for user-facing strings so both English and Japanese environments remain supported.
