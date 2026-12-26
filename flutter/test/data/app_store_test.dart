import 'dart:convert';
import 'dart:io';

import 'package:apalagi/data/app_store.dart';
import 'package:apalagi/item.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'fakes.dart';

const _never = Duration(days: 1);
const _upToDate = 'Everything is up to date.';

void main() {
  late Directory directory;
  late FakePreferences preferences;
  late FakeServer server;

  setUp(() {
    directory = temporaryDirectory();
    server = FakeServer();
    preferences = FakePreferences()
      ..values.addAll({'syncEnabled': true, 'serverUrl': server.url});
    FlutterSecureStorage.setMockInitialValues({'writeKey': writeKey});
  });

  Future<AppStore> open({
    FakeServer? on,
    Duration syncDelay = _never,
    Duration cleanupInterval = _never,
    void Function(List<String>)? onOpenTodos,
  }) async {
    final store = await AppStore.open(
      directory: directory,
      client: (on ?? server).client,
      preferences: preferences,
      syncDelay: syncDelay,
      cleanupInterval: cleanupInterval,
      onOpenTodos: onOpenTodos,
    );
    addTearDown(() async {
      await store.flush();
      store.dispose();
    });
    return store;
  }

  /// Another launch, as after the app was killed.
  Future<AppStore> reopen(AppStore store) async {
    await store.flush();
    return open();
  }

  File file(String name) => File('${directory.path}/$name');

  /// Puts [items] on disk as they are, past save()'s checks.
  void seed(List<Item> items) =>
      file('items.json').writeAsStringSync(jsonEncode(items));

  List<Item> live(AppStore store) => [
    for (final item in store.items)
      if (!item.deleted) item,
  ];
  List<String> titles(AppStore store) => [
    for (final item in live(store)) item.title,
  ];
  Item named(AppStore store, String title) =>
      live(store).singleWhere((item) => item.title == title);

  Future<void> syncs(AppStore store) async {
    await store.sync();
    expect(store.status, _upToDate);
  }

  group('items', () {
    test('survive a reopen', () async {
      var store = await open();
      store.save(Item(title: ' Milk '));
      store.save(Item(title: 'Idea', notes: 'Text', kind: ItemKind.note));
      store.toggle(named(store, 'Milk'));
      store.delete(named(store, 'Idea'));
      final before = store.items;

      store = await reopen(store);
      expect(store.items, before);
      expect(titles(store), ['Milk']);
      expect(named(store, 'Milk').completed, isTrue);
      expect(file('items.json.tmp').existsSync(), isFalse);
    });

    test('are written in order', () async {
      final store = await open();
      final item = Item(title: 'First');
      for (var i = 0; i <= 50; i++) {
        store.save(item.copyWith(title: 'Edit $i'));
      }
      expect(titles(await reopen(store)), ['Edit 50']);
    });

    test('with an invalid title are refused', () async {
      final store = await open();
      store.save(Item(title: '  '));
      store.save(Item(title: 'x' * 161));
      expect(store.items, isEmpty);
      expect(store.status, 'Todo titles can contain at most 160 characters.');
    });

    test('with an invalid title can be toggled and deleted', () async {
      seed([Item(title: 'x' * 161), Item(title: '')]);
      final store = await open();
      store.toggle(store.items.first);
      expect(store.items.first.completed, isTrue);
      store.items.forEach(store.delete);
      expect(live(store), isEmpty);
      expect(live(await reopen(store)), isEmpty);
    });

    test('toggle keeps newer edits when given a stale copy', () async {
      final store = await open();
      final stale = Item(title: 'Old');
      store.save(stale);
      store.save(stale.copyWith(title: 'New'));
      store.toggle(stale);
      expect(named(store, 'New').completed, isTrue);
    });

    test('that are unreadable are moved aside, not overwritten', () async {
      file('items.json').writeAsStringSync('[{"id": broken');
      var store = await open();
      expect(store.status, startsWith('Could not read saved items.'));
      final backup = directory.listSync().whereType<File>().singleWhere(
        (file) => file.path.contains('items.unreadable-'),
      );
      expect(store.status, contains(backup.uri.pathSegments.last));

      store.save(Item(title: 'New'));
      await store.sync();
      expect(store.status, contains('Could not read saved items.'));
      store = await reopen(store);
      expect(titles(store), ['New']);
      expect(backup.readAsStringSync(), '[{"id": broken');
      expect(store.status, isEmpty);
    });

    test('that cannot be saved are reported until they can', () async {
      final store = await open();
      final blocker = Directory(file('items.json').path)..createSync();
      store.save(Item(title: 'A'));
      await eventually(() => store.status == 'Could not save items.');
      blocker.deleteSync();
      store.save(Item(title: 'B'));
      await eventually(() => store.status.isEmpty);
      expect(titles(await reopen(store)), ['A', 'B']);
    });
  });

  group('open todos', () {
    test('are published newest first on open and on every change', () async {
      seed([
        Item(title: 'Old', updatedAt: DateTime.utc(2020)),
        Item(title: 'Newer', updatedAt: DateTime.utc(2021)),
        Item(title: 'Done', completed: true),
        Item(title: 'Gone', deleted: true),
        Item(title: 'Note', kind: ItemKind.note),
      ]);
      final calls = <List<String>>[];
      final store = await open(onOpenTodos: calls.add);
      expect(calls, [
        ['Newer', 'Old'],
      ]);
      store.save(Item(title: 'Newest'));
      expect(calls.last, ['Newest', 'Newer', 'Old']);
      store.toggle(named(store, 'Newer'));
      expect(calls.last, ['Newest', 'Old']);
      server.add('Remote');
      await syncs(store);
      expect(calls.last, contains('Remote'));
    });

    test('may fail to publish', () async {
      final sync = await open(onOpenTodos: (_) => throw StateError('sync'));
      sync.save(Item(title: 'A'));
      final async = await open(
        onOpenTodos: (_) => Future<void>.error(StateError('async')),
      );
      async.save(Item(title: 'B'));
      final late = await open(onOpenTodos: (_) async => throw StateError('x'));
      late.save(Item(title: 'C'));
      await Future<void>.delayed(Duration.zero);
      expect(titles(late), contains('C'));
    });
  });

  test('completed todos are cleaned up on a timer', () async {
    final store = await open(cleanupInterval: const Duration(milliseconds: 30));
    store.save(Item(title: 'Open'));
    store.save(Item(title: 'Done', completed: true));
    store.save(Item(title: 'Note', completed: true, kind: ItemKind.note));
    await eventually(() => live(store).length == 2);
    expect(titles(store), ['Open', 'Note']);
    expect(store.items, hasLength(3));
  });

  group('settings', () {
    test('survive a reopen', () async {
      preferences.values.clear();
      FlutterSecureStorage.setMockInitialValues({});
      var store = await open();
      expect(store.syncEnabled, isFalse);
      expect(store.serverUrl, defaultServerUrl);
      expect(store.writeKey, isEmpty);

      store.setSyncEnabled(true);
      store.setServerUrl(server.url);
      for (var i = 1; i <= writeKey.length; i++) {
        store.setWriteKey(writeKey.substring(0, i));
      }
      await syncs(store);
      final synced = store.lastSynced;
      store = await reopen(store);
      expect(store.syncEnabled, isTrue);
      expect(store.serverUrl, server.url);
      expect(store.writeKey, writeKey);
      expect(store.lastSynced, synced);
      expect('${preferences.values}', isNot(contains(writeKey)));

      store.setWriteKey('');
      expect((await reopen(store)).writeKey, isEmpty);
    });

    test('must be usable before anything is sent', () async {
      final store = await open();
      store.setServerUrl('http://todo.test');
      await store.sync();
      expect(store.status, 'Enter a valid HTTPS base URL in Settings.');
      store.setServerUrl(server.url);
      store.setWriteKey(' ');
      await store.sync();
      expect(store.status, 'Enter your TODO_WRITE_KEY in Settings.');
      store.setSyncEnabled(false);
      await store.sync();
      expect(server.log, isEmpty);
    });

    test('with a wrong or read-only key are explained', () async {
      final store = await open();
      store.save(Item(title: 'A'));
      store.setWriteKey('wrong-key-wrong-key-wrong-key');
      await store.sync();
      expect(store.status, contains('Invalid key.'));
      store.setWriteKey(readKey);
      await store.sync();
      expect(store.status, contains('This key cannot write todos.'));
      expect(store.syncing, isFalse);
    });
  });

  group('sync', () {
    test('sends creates, edits, completions and deletions', () async {
      final store = await open();
      store.save(Item(title: 'A'));
      store.save(Item(title: 'B', completed: true));
      store.save(Item(title: 'Note', kind: ItemKind.note));
      store.save(Item(title: 'Never sent'));
      store.delete(named(store, 'Never sent'));
      await syncs(store);
      expect(server.titles, ['A', 'B']);
      expect(server.named('A')['completed'], isFalse);
      expect(server.named('B')['completed'], isTrue);

      store.save(named(store, 'A').copyWith(title: 'A2'));
      await syncs(store);
      expect(server.titles, ['A2', 'B']);
      store.toggle(named(store, 'A2'));
      await syncs(store);
      expect(server.named('A2')['completed'], isTrue);
      store.delete(named(store, 'A2'));
      await syncs(store);
      expect(server.titles, ['B']);
      expect(titles(store), ['B', 'Note']);
    });

    test('receives creates, edits, completions and deletions', () async {
      final store = await open();
      final a = server.add('A');
      server.add('B', completed: true);
      await syncs(store);
      expect(titles(store), unorderedEquals(['A', 'B']));
      expect(named(store, 'B').completed, isTrue);

      final id = named(store, 'A').id;
      server.edit(a, title: 'A2', completed: true);
      await syncs(store);
      expect(named(store, 'A2').id, id);
      expect(named(store, 'A2').completed, isTrue);

      server.todos.remove(a);
      await syncs(store);
      expect(titles(store), ['B']);
      expect(server.titles, ['B']);
      expect(server.count('POST') + server.count('PATCH'), 0);
    });

    test('sends nothing when nothing changed, also after a reopen', () async {
      var store = await open();
      server.add('Remote');
      store.save(Item(title: 'Local'));
      await syncs(store);
      store = await reopen(store);
      server.log.clear();
      await syncs(store);
      expect(server.log, ['GET /api/todos']);
      expect(titles(store), unorderedEquals(['Local', 'Remote']));
    });

    test('creates no duplicates after failing halfway', () async {
      var store = await open();
      store.save(Item(title: 'A', completed: true));
      store.save(Item(title: 'B'));
      server.before = (request) =>
          request.method == 'PATCH' ? FakeServer.error(500, 'Down') : null;
      await store.sync();
      expect(store.status, 'Sync failed: HTTP 500: Down');
      expect(server.titles, ['A']);

      server.before = null;
      store = await reopen(store);
      await syncs(store);
      expect(server.titles, ['A', 'B']);
      expect(server.named('A')['completed'], isTrue);
      expect(titles(store), ['A', 'B']);
    });

    test('recovers when killed between writing records and items', () async {
      var store = await open();
      server.add('Remote');
      await syncs(store);
      await store.flush();
      file('items.json').deleteSync();
      store = await open();
      await syncs(store);
      expect(titles(store), ['Remote']);
      expect(server.titles, ['Remote']);
    });

    test('explains a lost connection', () async {
      final store = await open();
      server.before = (_) => throw http.ClientException('No route');
      await store.sync();
      expect(store.status, 'Sync failed: Could not connect: No route');
    });

    test('waits for quick edits and then runs once', () async {
      final store = await open(syncDelay: const Duration(milliseconds: 60));
      final item = Item(title: 'A');
      for (final title in ['A', 'AB', 'ABC']) {
        store.save(item.copyWith(title: title));
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(server.log, isEmpty);
      await eventually(() => store.status == _upToDate);
      expect(server.log, ['POST /api/todos', 'GET /api/todos']);
      expect(server.titles, ['ABC']);
    });

    test('keeps edits made during a request, then sends them', () async {
      final store = await open(syncDelay: const Duration(milliseconds: 5));
      final edited = server.add('Edited');
      final deleted = server.add('Deleted');
      await syncs(store);
      server.edit(edited, title: 'Remote edit');
      server.after = (request) {
        if (request.method != 'GET') return;
        server.after = null;
        store.save(named(store, 'Edited').copyWith(title: 'Local edit'));
        store.delete(named(store, 'Deleted'));
        store.save(Item(title: 'Added'));
      };
      await store.sync();
      expect(titles(store), unorderedEquals(['Local edit', 'Added']));
      await eventually(() => server.titles.contains('Added'));
      await eventually(() => !store.syncing);
      expect(server.titles, unorderedEquals(['Local edit', 'Added']));
      expect(server.todos.keys, isNot(contains(deleted)));
    });

    test('keeps an edit made while its todo is created', () async {
      final store = await open(syncDelay: const Duration(milliseconds: 5));
      store.save(Item(title: 'A'));
      server.after = (request) {
        if (request.method != 'POST') return;
        store.save(named(store, 'A').copyWith(title: 'A2'));
      };
      await store.sync();
      expect(titles(store), ['A2']);
      await eventually(() => server.titles.single == 'A2');
      expect(server.count('POST'), 1);
    });

    test('joins the running sync', () async {
      final store = await open();
      await Future.wait([store.sync(), store.sync()]);
      expect(server.count('GET'), 1);
    });

    test('does not delete a todo that paging skipped', () async {
      final store = await open();
      for (var i = 0; i < 60; i++) {
        server.add('Todo $i');
      }
      await syncs(store);
      expect(live(store), hasLength(60));

      // Completing a todo on page one moves the first of page two onto it.
      final skipped = server.named('Todo 9')['id'];
      server.log.clear();
      server.after = (_) {
        server.after = null;
        server.edit(server.named('Todo 59')['id']! as String, completed: true);
      };
      await syncs(store);
      expect(server.log, contains('GET /api/todos/$skipped'));
      expect(live(store), hasLength(60));
      expect(server.count('POST'), 0);
      await syncs(store);
      expect(live(store), hasLength(60));
      expect(named(store, 'Todo 59').completed, isTrue);
    });

    test('deletes nothing when a missing todo cannot be checked', () async {
      final store = await open();
      final id = server.add('A');
      await syncs(store);
      server.todos.remove(id);
      server.before = (request) =>
          request.url.path.endsWith(id) ? FakeServer.error(500, 'Down') : null;
      await store.sync();
      expect(store.status, 'Sync failed: HTTP 500: Down');
      expect(titles(store), ['A']);
      server.before = null;
      await syncs(store);
      expect(live(store), isEmpty);
    });

    test('a 404 for everything loses nothing', () async {
      final store = await open();
      server.add('A');
      server.add('B');
      await syncs(store);
      store.toggle(named(store, 'A'));
      store.delete(named(store, 'B'));
      server.before = (_) => FakeServer.error(404, 'Not found');
      await store.sync();
      expect(store.status, startsWith('Sync failed'));
      expect(titles(store), ['A']);
      server.before = null;
      await syncs(store);
      expect(server.titles, ['A']);
      expect(server.named('A')['completed'], isTrue);
      expect(titles(store), ['A']);
    });

    test('an edited todo deleted elsewhere is deleted here', () async {
      final store = await open();
      final id = server.add('A');
      await syncs(store);
      server.todos.remove(id);
      store.toggle(named(store, 'A'));
      await syncs(store);
      expect(live(store), isEmpty);
      await syncs(store);
      expect(server.todos, isEmpty);
    });

    test('a rejected todo does not stop the others', () async {
      final store = await open();
      server.add('Good');
      await syncs(store);
      store.save(Item(title: 'Bad\u0007new'));
      store.save(named(store, 'Good').copyWith(title: 'Bad\u0007edit'));
      store.save(Item(title: 'Fine'));
      server.add('Remote');
      await store.sync();

      expect(store.status, contains('"Bad\u0007new" (Invalid input: Title'));
      expect(store.status, contains('"Bad\u0007edit" (Invalid input: Title'));
      expect(store.lastSynced, isNotNull);
      expect(server.titles, ['Good', 'Remote', 'Fine']);
      expect(
        titles(store),
        unorderedEquals(['Bad\u0007new', 'Bad\u0007edit', 'Fine', 'Remote']),
      );

      store.save(named(store, 'Bad\u0007edit').copyWith(title: 'Better'));
      store.delete(named(store, 'Bad\u0007new'));
      await syncs(store);
      expect(server.titles, ['Better', 'Remote', 'Fine']);
    });

    test('whitespace the server collapses is not sent again', () async {
      final store = await open();
      store.save(Item(title: 'Two  \t words'));
      // Without the list the app keeps its own spelling.
      server.before = (request) =>
          request.method == 'GET' ? FakeServer.error(500, 'Down') : null;
      await store.sync();
      await store.sync();
      expect(titles(store), ['Two  \t words']);
      expect(server.count('PATCH'), 0);

      server.before = null;
      await syncs(store);
      expect(titles(store), ['Two words']);
      store.save(named(store, 'Two words').copyWith(title: 'Two   words'));
      await syncs(store);
      expect(server.count('PATCH'), 0);
      expect(server.titles, ['Two words']);
    });

    test('keeps separate records per server', () async {
      final other = FakeServer(host: 'other.test');
      var store = await open();
      store.save(Item(title: 'A'));
      await syncs(store);
      await store.flush();

      store = await open(on: other);
      store.setServerUrl('${other.url}/');
      other.add('Other');
      await syncs(store);
      expect(other.titles, unorderedEquals(['A', 'Other']));
      expect(titles(store), unorderedEquals(['A', 'Other']));
      await store.flush();

      // Back on the first server, 'A' is still known there.
      store = await open();
      store.setServerUrl(' ${server.url}/ ');
      await syncs(store);
      expect(server.titles, unorderedEquals(['A', 'Other']));
      expect(titles(store), unorderedEquals(['A', 'Other']));
    });

    for (final (name, change) in <(String, void Function(AppStore))>[
      ('server', (store) => store.setServerUrl('https://other.test')),
      ('key', (store) => store.setWriteKey(readKey)),
      ('switch', (store) => store.setSyncEnabled(false)),
    ]) {
      test('stops applying when the $name changes midway', () async {
        final store = await open();
        server.add('Remote');
        store.save(Item(title: 'A'));
        store.save(Item(title: 'B'));
        server.after = (_) {
          server.after = null;
          change(store);
        };
        await store.sync();
        expect(server.log, ['POST /api/todos']);
        expect(titles(store), ['A', 'B']);
        expect(store.status, isEmpty);
        expect(store.syncing, isFalse);

        // The todo that was already created is remembered.
        store.setServerUrl(server.url);
        store.setWriteKey(writeKey);
        store.setSyncEnabled(true);
        await syncs(store);
        expect(server.titles, unorderedEquals(['Remote', 'A', 'B']));
      });
    }

    test('unreadable history turns sync off', () async {
      var store = await open();
      store.save(Item(title: 'A'));
      await syncs(store);
      await store.flush();
      server.log.clear();
      file('todo-sync.json').writeAsStringSync('{"broken');

      store = await open(syncDelay: Duration.zero);
      expect(store.syncEnabled, isFalse);
      expect(store.status, contains('Could not read the sync history'));
      store.scheduleSync();
      await store.sync();
      expect((await reopen(store)).syncEnabled, isFalse);
      expect(server.log, isEmpty);
      expect(
        directory.listSync().where(
          (file) => file.path.contains('todo-sync.unreadable-'),
        ),
        hasLength(1),
      );
    });
  });

  test('disposing during a sync is safe', () async {
    final store = await AppStore.open(
      directory: directory,
      client: server.client,
      preferences: preferences,
    );
    server.add('Remote');
    server.after = (_) => store.dispose();
    await store.sync();
    await store.flush();
    expect(store.items, isEmpty);
  });
}
