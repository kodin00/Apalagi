# Apalagi

Apalagi is a personal todos-and-notes app. Items live on your device by default, and todos can optionally sync to a server you run yourself. Notes never leave the phone through sync.

The repo has three parts:

## SwiftUI app and widget (macOS/iOS)

The original app: [MyApp/](MyApp/) holds the macOS and iOS app (including the macOS menu bar item), [ApalagiWidget/](ApalagiWidget/) is the home-screen widget extension that shows your open todos, and [Apalagi.xcodeproj](Apalagi.xcodeproj) is the Xcode project that builds both. Open the project in Xcode, pick a scheme, and build and run from there. This part has no README of its own and no standalone test suite.

## Flutter app for Android

[flutter/](flutter/) is a Flutter port of the SwiftUI app for Android, with its own home-screen widget. Its Flutter version is pinned in `flutter/.fvmrc`. See [flutter/README.md](flutter/README.md) for running it, installing it on a phone, and turning on sync. In short, from the `flutter/` folder:

```sh
fvm install
fvm flutter pub get
fvm flutter run
fvm flutter test
```

## Sync server

[Worker/](Worker/) is an optional, single-user sync endpoint for todos, backed by a Cloudflare Worker and Workers KV. Both apps can point at it: set its URL and token in each app's Settings. See [Worker/README.md](Worker/README.md) for setup, the sync protocol, and how to run it locally or deploy it. Run its tests from the `Worker/` folder with:

```sh
npm test
```
