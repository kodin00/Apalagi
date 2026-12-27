> PUBLIC

# Apalagi

Two separate todo apps that share a sync API but no code: Swift (`MyApp/`, `ApalagiWidget/`) and Flutter for Android (`flutter/`). A change to one is not a change to the other; port it only when asked. [README.md](README.md) lists how they differ and the API they call.

`Worker/` is a legacy example that serves `/sync`. Both apps call `/api/todos` on a server whose code is not in this repo, so a sync bug is never fixed in `Worker/`.

## Checks

Run those for the part you changed:

- `flutter/`: `fvm dart format lib test`, `fvm flutter analyze`, `fvm flutter test`. Always go through `fvm`; the version is pinned.
- `Worker/`: `npm test`. It needs no install.
- Swift: there is no test target. Build the `Apalagi` scheme for both macOS and iOS, since much of the code is behind `#if os(...)`, and say that it was only built.

## Sync rules, both apps

These protect people's todos. Keep them when you touch storage or sync:

- An item's local `id` is not its server id. `todo-sync.json` maps one to the other, per server. After a `POST`, save the mapping before doing anything else, or a failure there uploads the todo twice.
- Deleting sets `deleted: true` and keeps the item, so that sync can tell the server.
- An edit made while a sync is running wins over that sync's result.
- If `todo-sync.json` can't be read, sync turns itself off, because uploading without it duplicates everything.
- Notes stay on the device.
- The write key lives only in the Keychain or `flutter_secure_storage`. Keep it out of logs, error messages and preferences. The server URL must be plain HTTPS.

## Swift

- VIPER: views call `ApalagiPresenter`, which calls `ApalagiInteractor` (storage and sync); `ApalagiRouter` holds navigation. `ApalagiModule` wires them together.
- On macOS the UI is the AppKit menu in `MenuBarController`; `ContentView` is iOS only.
- The widget only reads `todoTitles` from the app group's `UserDefaults`, written by `updateWidget()`. The group name appears in both entitlements files, the interactor and the widget.
- `workerURL` and `workerToken` are old names for the server URL and write key. They are storage keys: renaming them loses people's settings.
- `project.xcproj` lists folders, not files, so new files in `MyApp/` and `ApalagiWidget/` join their target by themselves.

## Flutter

- Screens in `lib/ui/` use the abstract `Store` (`lib/store.dart`). `lib/data/app_store.dart` implements it, and UI tests use `test/ui/fake_store.dart`: a new `Store` member goes in all three.
- Import `package:material_ui/material_ui.dart`, not `package:flutter/material.dart`.
- `Item` is immutable: `copyWith`, then `store.save`.
- `FakeServer` in `test/data/fakes.dart` stands in for the real server, including older ones without `going` and `position`. Test sync changes against every `Era`.
- `items.json` from older versions must still load, notes included.
- Todo order, tags and how long Done lasts follow Kantui, another client of the same server. Ask before changing them.
- The home-screen widget is native (`TodoWidget.kt`) and draws without starting Flutter. The keys in `lib/ui/home_widget.dart` must match the ones it reads.
