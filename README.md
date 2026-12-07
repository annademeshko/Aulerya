# Aulerya

A native, local-first photo organizer for iPhone. Sort your camera roll one swipe at a time, review the items you marked, and remove only the ones you confirm through Apple's Photos system dialog.

**Development preview · version 0.1.0**

## Features

- Sort supported photos by month, album or collection. Swipe left to mark for deletion and right to keep; buttons provide the same actions.
- Undo the last sorting decision, review the queue and remove marks without deleting media.
- Review exact duplicates and visually similar photos, sort videos and inspect measured media sizes. Similarity is an estimate, not proof of identical content.
- Keep sorting decisions locally across launches. No account, backend or external Swift package dependencies are required.

Deleting from Apple Photos may sync to other devices through iCloud. Recently Deleted is managed by iOS; measured media sizes are not a promise of freed storage. Live Photos and bursts are excluded from sorting in this build. Limited access shows only the items you authorize.

## Install on your iPhone from source

You need a compatible Mac with Xcode 27.2 (including iOS support), an iPhone running iOS 26 or later, and your own Apple Account. The development build has been tested with the iOS 27.2 SDK; the minimum deployment target does not establish compatibility with every supported device or OS version.

1. Download the source from GitHub using **Code → Download ZIP**, or clone the repository. Extract the ZIP if applicable.
2. Open `Tidy.xcworkspace` in Xcode. The internal project and scheme are named `Tidy`; the installed app is named Aulerya.
3. In Xcode → Settings → Apple Accounts, sign in with your own Apple Account. Connect and trust your iPhone. Follow Xcode's instructions to enable Developer Mode if necessary.
4. Select the Tidy app target → Signing & Capabilities. Enable automatic signing, choose your own Personal Team (or developer team), and use a unique bundle identifier. Do not use another developer's team, signing certificate or provisioning profile. Alternatively, copy `Config/LocalSigning.example.xcconfig` to `Config/LocalSigning.xcconfig` and fill in your own team and bundle identifier. That local file is ignored by Git.
5. Select your iPhone as the run destination and press Run (⌘R). Grant photo access only when you are ready; limited access is supported.
6. If you use a free Personal Team, Apple's development provisioning expires after seven days. Rebuild and reinstall from Xcode as needed. Keep the same team and bundle identifier when reinstalling if you want to retain the app's local data. Do not uninstall the app just to refresh signing.

A ZIP or unsigned IPA cannot be installed by tapping it on an iPhone. This source-build method requires Xcode; it is not an App Store or TestFlight distribution.

Apple's instructions: [Run an app on your device](https://developer.apple.com/documentation/xcode/running-your-app-on-simulated-or-physical-devices) · [Personal Team limitations](https://developer.apple.com/help/account/basics/about-your-developer-account/).

## Build and test

For a simulator build, no Apple developer credentials are needed. Start with a dedicated disposable iPhone simulator; do not use a simulator containing personal media.

```bash
xcodebuild -workspace Tidy.xcworkspace -scheme Tidy \
  -configuration Debug -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build
```

List available simulators using `xcrun simctl list devices available`. Run the safe suite with the UUID of an existing dedicated simulator:

```bash
bash scripts/test-safe.sh YOUR_SIMULATOR_UDID
```

The script selects unit tests and fixture-only functional UI tests. It does not import photos, delete assets, change signing or run on a connected phone. GitHub Actions uses the same script. Performance tests are available separately.

**PhotoKit integration tests are opt-in.** They can issue real Photos deletion transactions. Run them only in a freshly created disposable simulator with the exact generated fixtures expected by the tests. The UI test runner must explicitly receive `TIDY_SYNTHETIC_PHOTOKIT_QA=1`; never enable this for an existing personal photo library or a physical device. Default runs skip these integration tests.

## Project structure

```text
Tidy.xcworkspace/               Xcode workspace
Tidy.xcodeproj/                 App and UI test targets
Tidy/                           App entry point and icon
TidyPackage/
  Sources/TidyFeature/          SwiftUI features, domain and PhotoKit services
  Tests/TidyFeatureTests/       Swift Testing tests
TidyUITests/                    XCUITest tests
Config/                         Build configuration
scripts/                        Safe test runner
```

## Privacy and safety

Photo access is managed through Apple's system permission controls. Aulerya processes media on the device; PhotoKit may download iCloud assets when needed. Swiping only updates the local journal. The app requests actual deletion only after Review and explicit user action, using the system confirmation. No originals are copied into the app's progress store.

Do not attach personal photos, asset identifiers, provisioning files or private diagnostic logs to issues. Describe the affected flow, device model, iOS version and reproduction steps using synthetic media.

## Contributing and reporting issues

Run the safe test suite before submitting changes. Use synthetic media to reproduce problems, never a personal photo library. See [Contributing](CONTRIBUTING.md) and [Privacy](PRIVACY.md) for details.

## Credits and licensing

Archivo and Gabarito are bundled under the SIL Open Font License; their license texts and source information are included in [Fonts](TidyPackage/Sources/TidyFeature/Resources/Fonts/).

The initial workspace was scaffolded using [XcodeBuildMCP](https://github.com/cameroncooke/XcodeBuildMCP). The scaffold's MIT notice is preserved in [Third-party notices](THIRD_PARTY_NOTICES.md).

Original source code is available under the [MIT License](LICENSE). The Aulerya name, logo, icon and original visual artwork are governed separately by [Artwork and brand terms](ARTWORK_LICENSE.md). Third-party fonts and components retain their own licenses. The three onboarding photographs are sourced under CC0 1.0; see [Third-party notices](THIRD_PARTY_NOTICES.md) for individual credits and source records.
