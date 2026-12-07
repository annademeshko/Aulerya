# Contributing to Aulerya

Aulerya is a local-first SwiftUI app. The internal workspace and scheme are named Tidy.

- Use the documented Xcode version and a dedicated simulator. Run `bash scripts/test-safe.sh SIMULATOR_UDID` before proposing changes.
- Keep sorting decisions separate from Photos transactions. Never delete on swipe. Only an explicitly reviewed selection may be submitted to PhotoKit for its system confirmation.
- Preserve the local deletion journal, error recovery, limited-access handling, gesture alternatives, accessibility and existing visual language.
- Do not use personal photos or real-device deletion in automated tests. PhotoKit integration tests are opt-in and require a disposable simulator with generated fixtures.
- Do not commit local signing settings, build output, screenshots containing personal information or asset identifiers.
- In an issue, include iOS and Xcode versions, device model, steps to reproduce, expected and actual behavior, and sanitized diagnostics. Do not post private media or secrets.

Original software contributions are licensed under MIT. Brand artwork and third-party material have separate terms. Do not submit images or other assets unless you have permission to redistribute them.
