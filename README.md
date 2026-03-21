# iOS modular project generator

Interactive shell script that scaffolds a **SwiftUI** iOS app with:

- `{ProjectName}.xcodeproj` (local SPM: **Core**, **DesignSystem**, optional **Features**)
- `{ProjectName}.xcworkspace` (app project + package folders for navigation)
- `Packages/Common/Core` — `Sources/Core/MVI/Store.swift`, `Sources/Core/Networking/*` (`NetworkError`, `Endpoint`, `RequestBuilder`, `HTTPClientProtocol`, `HTTPClient`), and `Sources/Core/Services/*` (`KeychainService` + **Security**, `UserDefaultsService` (`init(defaults:)` for standard or suite)). No third-party HTTP stack.

## Usage

From the repo root (folder `tools/ios-project-generator/`):

```bash
./tools/ios-project-generator/create-ios-modular-app.sh
```

Templates are loaded from `./templates/` relative to the script (works from any working directory). **Python 3** is required for template substitution (author names may contain characters that are unsafe for `sed`).

The script asks for an **author name** (after the project name) and uses it in the standard Xcode-style file header (`Created by … on …`). The default suggestion is `git config user.name`, then `id -F`, if available.

## After generation

```bash
open "/path/to/root/YourApp.xcworkspace"
xcodebuild -workspace "/path/to/root/YourApp.xcworkspace" -scheme "YourApp" -resolvePackageDependencies
xcodebuild -workspace "/path/to/root/YourApp.xcworkspace" -scheme "YourApp" -destination 'generic/platform=iOS Simulator' build
```

If multiple simulators share the same name, add an explicit OS, e.g. `-destination 'platform=iOS Simulator,name=iPhone 16,OS=18.6'`.

## Notes

- **Project name** must normalize to a valid Swift identifier (letters/digits, starts with a letter). Multi-word names like `my app` become `MyApp`. Single-token names like `DemoApp` keep interior capitals.
- **Package.swift** maps the iOS major version to `.v13`…`.v18` (values above 18 are clamped with a warning). **`swift-tools-version` follows that major** so PackageDescription always defines the matching `.vN`: **5.5** (iOS 13–15), **5.7** (16), **5.9** (17), **6.0** (18).
- Trimming avoids `xargs` so the script behaves in restricted environments.
- **Author** in headers is taken interactively; the header date is the generation date as `DD.MM.YY` (e.g. `20.03.26`), via system `date`.
- **Core** exposes `@MainActor` `final class Store<S: ObservableObject, I>` (`import Core`). `S` is your feature state object (`ObservableObject`); nested changes are forwarded via Combine so views observing the store refresh. Keep heavy I/O outside the store; **network I/O belongs in `Networking`** (`HTTPClient` + `request(_:)`, conform to `Endpoint`, `RequestBuilder.build(from:)` sets JSON `Accept` / optional `Content-Type`, `NetworkError` + `LocalizedError`). `HTTPClient` uses private `performRequest` (`URLSession.dataTask` + `async` continuations; iOS 13+ package floor).
- **`Services`**: `KeychainService` (**Security**, generic password) exposes `save` / `read` (nil if missing) / `delete` for **String** values keyed by string; default `service` is `Bundle.main.bundleIdentifier` with a fallback id—override `init(service:)` when needed. `UserDefaultsService` wraps `UserDefaults` (`defaults:` injectable for app groups); generic `set`/`get` use JSON (`Encodable`/`Decodable`), plus `bool`/`set(Bool)` and `remove`.
