# Apalagi

Todos and notes, kept on your device, with optional todo sync to your own server. The repo has three parts:

## The SwiftUI app and its widget

`MyApp/` holds the app source, `ApalagiWidget/` the home-screen widget it embeds, and `Apalagi.xcodeproj` the Xcode project with the `Apalagi` and `ApalagiWidgetExtension` targets. Open `Apalagi.xcodeproj` in Xcode and run the `Apalagi` scheme (Cmd+R) on iOS or macOS; the widget is installed along with the app.

## The Flutter app for Android

`flutter/` is an Android port of the SwiftUI app, including its own home-screen widget. Its version of Flutter is pinned; see [flutter/README.md](flutter/README.md) for how to run, test, and install it (`fvm flutter run`, `fvm flutter test`).

## The sync server

`Worker/` is an optional single-user sync endpoint for todos on Cloudflare Workers KV. The apps keep working from local data without it. See [Worker/README.md](Worker/README.md) for setup with Wrangler and the sync protocol; tests run with `npm test` from that folder.
