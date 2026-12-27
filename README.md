# Apalagi

Apalagi is a personal todos-and-notes app that keeps your data on the device, with optional todo sync to a server you run yourself. It is written in SwiftUI for Apple platforms, ported to Flutter for Android, and comes with an optional sync server built on Cloudflare Workers.

The repo has three parts:

## SwiftUI app and home-screen widget

The original app for iPhone and iPad, in `MyApp/`, with a WidgetKit home-screen widget in `ApalagiWidget/`. On macOS it runs as a menu bar app. Both are built from the Xcode project `Apalagi.xcodeproj`, which has the `Apalagi` and `ApalagiWidgetExtension` targets.

There is no test target in the project; open `Apalagi.xcodeproj` in Xcode and build and run the `Apalagi` scheme.

## Flutter app for Android

`flutter/` holds a port of the SwiftUI app for Android 7 or newer, with its own home-screen widget and the same optional todo sync. Flutter's version is pinned in `flutter/.fvmrc`. From the `flutter/` folder:

```sh
fvm install
fvm flutter pub get
fvm flutter run
fvm flutter test
```

See [flutter/README.md](flutter/README.md) for installing on a phone over Wi-Fi and turning on sync.

## Sync server

`Worker/` is an optional, single-user sync endpoint backed by Cloudflare Workers KV. It exposes `GET /sync` and `PUT /sync` with bearer-token auth; the apps can be used without it. From the `Worker/` folder, `npm test` runs the unit tests and `npx wrangler dev` runs it locally.

See [Worker/README.md](Worker/README.md) for KV namespace setup, secrets, and deploying with `npx wrangler deploy`.
