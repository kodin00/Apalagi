> PUBLIC

# Apalagi

A small todos app that keeps your data on your own devices. It comes in two versions:

- **Swift** (`MyApp/` and `ApalagiWidget/`, built from `Apalagi.xcodeproj`): a SwiftUI app for the iPhone (iOS 18+, iPhone only) and, built from the same code, a Mac menu bar app (macOS 15+). Both come with a widget showing your open todos.
- **Flutter** (`flutter/`): an Android app (Android 7+) ported from the Swift one. See [flutter/README.md](flutter/README.md) for details.
- **Worker/**: a legacy example of the old sync protocol. The current apps cannot sync with it — see [Worker/README.md](Worker/README.md).

## How the two apps differ

- **Sections**: the Swift app has Todos and Notes tabs, with a "Completed" section under the open todos. The Flutter app shows one list in Kantui's order: Todo, Going and Done; from 600 dp wide, Todo and Going stand side by side. The Swift app has no Going.
- **Order**: the Swift app lists newest first. The Flutter app orders by `position`, Going and Done keeping their list order.
- **Tags**: only the Flutter app shows `[tag]` prefixes as coloured chips. The Swift app shows plain titles.
- **Completed todos**: in the Swift app they are deleted at the next ten-minute check. In the Flutter app they stay in Done for a day, then are deleted.
- **Notes**: the Swift app has a separate Notes tab. The Flutter app has none; notes made in the old version stay in the app's data but are not shown. In both apps, notes on a todo are shown but never synced.
- **Widgets**: the Swift widget lists open todo titles, without tags or Going. The Android home widget shows open todos with their tags, those in Going first.

## Run and tests

- Swift: open `Apalagi.xcodeproj` in Xcode and run the `Apalagi` scheme. There is no test target.
- Flutter: `cd flutter`, then `fvm install`, `fvm flutter run`, `fvm flutter test`. See [flutter/README.md](flutter/README.md) for the details.
- Worker: `npm test` in `Worker/`.

## Sync

Sync is off by default. In Settings, enter your server's HTTPS base URL (for example `https://todo.example.com`) and a `TODO_WRITE_KEY`, then switch sync on. Todos sync after changes and when the app opens; notes never leave the device. The server is not in this repo — you run your own.

Both apps talk to the same REST API under `/api/todos`, sending `Authorization: Bearer <TODO_WRITE_KEY>` on every request:

- `GET /api/todos?limit=50&offset=0` — paged list, returns `{ "todos": [...], "next_offset": ... }`.
- `GET /api/todos/<id>` — one record.
- `POST /api/todos` with `{ "title": ... }` — creates, returns 201.
- `PATCH /api/todos/<id>` with `{ "title": ..., "completed": ... }` — updates, returns 200.
- `DELETE /api/todos/<id>` — returns 204.

A record has `id`, `title`, `completed` and `updated_at` (ISO 8601). The Flutter app additionally sends and reads `going` (bool) and `position` (int) when the server supports them. The Swift app sends only `title` and `completed`.

## Worker

`Worker/` is a legacy example of a single-user sync endpoint backed by Cloudflare Workers KV. It serves a different protocol (`GET`/`PUT /sync`) from the one the current apps use, so neither app can sync with it. See [Worker/README.md](Worker/README.md).
