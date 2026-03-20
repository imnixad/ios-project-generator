# iOS modular project generator

Interactive shell script that scaffolds a **SwiftUI** iOS app with:

- `{ProjectName}.xcodeproj` (local SPM: **Core**, **DesignSystem**, optional **Features**)
- `{ProjectName}.xcworkspace` (app project + package folders for navigation)
- `Packages/Common/Core`, `Packages/Common/DesignSystem`, `Packages/Features/<Name>/`

## Usage

From the repo root (folder `tools/ios-project-generator/`):

```bash
./tools/ios-project-generator/create-ios-modular-app.sh
```

Templates are loaded from `./templates/` relative to the script (works from any working directory).

## After generation

```bash
open "/path/to/root/YourApp.xcworkspace"
xcodebuild -workspace "/path/to/root/YourApp.xcworkspace" -scheme "YourApp" -resolvePackageDependencies
xcodebuild -workspace "/path/to/root/YourApp.xcworkspace" -scheme "YourApp" -destination 'generic/platform=iOS Simulator' build
```

If multiple simulators share the same name, add an explicit OS, e.g. `-destination 'platform=iOS Simulator,name=iPhone 16,OS=18.6'`.

## Notes

- **Project name** must normalize to a valid Swift identifier (letters/digits, starts with a letter). Multi-word names like `my app` become `MyApp`. Single-token names like `DemoApp` keep interior capitals.
- **Package.swift** uses `swift-tools-version: 5.9` and maps the iOS major version to `.v13`…`.v18` (values above 18 are clamped with a warning).
- Trimming avoids `xargs` so the script behaves in restricted environments.
