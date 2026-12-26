> PUBLIC

# Apalagi for Android

Todos, kept on the phone, with optional sync to your own server. A Flutter port of the SwiftUI app in the folder above. Needs Android 7 or newer.

- The list has three parts, as in Kantui: Todo, Going and Done. From 600 dp wide (tablets, most phones on their side), Todo and Going stand side by side.
- Long-press a todo to start it or move it back to Todo.
- `[api] Fix it` shows `API` as a coloured tag, by the same rules as Kantui. The colours are the app's own.
- Done todos are deleted after a day, on the server too.

The home-screen widget shows your open todos with their tags, those in Going first: long-press the home screen, tap Widgets, then Apalagi.

## Run

Flutter's version is pinned in `.fvmrc`. From this folder:

```sh
fvm install
fvm flutter pub get
fvm flutter run
fvm flutter test
```

## Install on a phone over Wi-Fi

Needs Android 11 or newer, with the phone and the Mac on the same network. (`adb` is in `~/Library/Android/sdk/platform-tools` if your shell can't find it.)

1. On the phone, turn on Developer options (tap Build number seven times in Settings), then open Wireless debugging inside it and switch it on.
2. Tap "Pair device with pairing code" and use the address it shows, then type the code when asked:

   ```sh
   adb pair <phone-ip>:<pairing-port>
   ```

3. Connect with the address on the main Wireless debugging screen. Its port is a different one, and it changes:

   ```sh
   adb connect <phone-ip>:<port>
   ```

4. Install. `--release` gives you the fast build that keeps working without the Mac:

   ```sh
   fvm flutter devices
   fvm flutter run --release -d <device-id>
   ```

Release builds are signed with this Mac's debug key. A build from another Mac won't install over it, and uninstalling first deletes the items on the phone.

## Turn on sync

In the app, open Settings, enter your server's HTTPS base URL and its `TODO_WRITE_KEY`, then switch on Sync. Todos sync after changes and when you open the app. The notes in a todo never leave the phone through sync.

With a server that knows `going` and `position`, the app and Kantui show the same order. An older server still works: Going then stays on this phone, and the list is oldest first.

Todos that were completed elsewhere more than a day before the app first sees them are neither shown nor deleted.

The key is stored encrypted on the phone and is left out of Android backups. Todos are included in them, so after moving to a new phone, enter the key and switch sync on again.

## Not ported

- The macOS menu bar app
- The iOS widget (Android has its own)
- Separate notes. The first version had a Notes tab; notes made there are still in the app's `items.json`, but no longer shown.
