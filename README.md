> PUBLIC

# Apalagi

Todos, kept on your device, with optional sync to your own server. There are two apps:

| | Runs on | Code |
|---|---|---|
| Swift app | iPhone (iOS 18 or newer) and the Mac menu bar (macOS 15 or newer) | `MyApp/`, with its widget in `ApalagiWidget/` |
| Flutter app | Android 7 or newer, with its own home-screen widget | `flutter/` |

`Worker/` is an earlier example of a sync server. Neither app can sync with it now; see [Sync](#sync).

## What each app does

| | Swift | Flutter |
|---|---|---|
| Sections | Open and completed | Todo, Going and Done |
| Order | Last changed first | The server's order, shared with Kantui |
| `[tag] title` | Shown as typed | Shown as a coloured tag |
| Completed todos | Deleted within about 10 minutes | Deleted after a day |
| Notes tab | On iPhone; notes never sync | No |

With sync on, deleting a completed todo also deletes it on the server. If you use both apps, the Swift app's shorter limit wins.

## Run the Swift app

Open `Apalagi.xcodeproj` in Xcode 27 and run the `Apalagi` scheme on a Mac or an iPhone. The widget is built with it. To sign it with your own account, change the team, the bundle identifiers and the app group `group.com.kodin.Apalagi` in both targets, their entitlements and the code that reads it.

On the Mac there is no Dock icon or main window: look for the checklist in the menu bar.

## Run the Flutter app

Flutter's version is pinned, so use [FVM](https://fvm.app):

```sh
cd flutter
fvm install
fvm flutter pub get
fvm flutter run
```

[flutter/README.md](flutter/README.md) covers installing on a phone over Wi-Fi and the details of sync.

## Tests

```sh
(cd flutter && fvm flutter analyze && fvm flutter test)
(cd Worker && npm test)
```

The Swift app has no tests.

## Sync

Sync is off until you turn it on in Settings, with your server's HTTPS base URL and its `TODO_WRITE_KEY`. The key is kept in the Keychain on Apple devices and in encrypted storage on Android.

The server is not in this repo. Both apps expect this API, with `Authorization: Bearer <key>` on every request:

| Request | Success |
|---|---|
| `GET /api/todos?limit=50&offset=<n>` | 200, `{ "todos": [...], "next_offset": <n or null> }` |
| `GET /api/todos/<id>` | 200, the todo |
| `POST /api/todos` | 201, the todo |
| `PATCH /api/todos/<id>` | 200, the todo |
| `DELETE /api/todos/<id>` | 204 |

A todo has `id` (a UUID), `title` (at most 160 characters), `completed`, `created_at` and `updated_at`. Servers that also have `going` and `position` sync those with the Flutter app. Errors are `{ "error": "<message>" }`.

[Worker/](Worker/README.md) speaks a different protocol, `GET` and `PUT /sync`, from before the apps moved to this API.
