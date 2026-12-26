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
    void Function(List<Item>)? onOpenTodos,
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

  /// Edits items.json or todo-sync.json the way an earlier version wrote it.
  void rewrite(String name, void Function(Map<String, dynamic> entry) edit) {
    final json = jsonDecode(file(name).readAsStringSync());
    final entries = json is List
        ? json
        : [
            for (final server in (json as Map).values)
              ...(server as Map).values,
          ];
    for (final entry in entries) {
      edit(entry as Map<String, dynamic>);
    }
    file(name).writeAsStringSync(jsonEncode(json));
  }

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
      store.save(Item(title: 'Idea', notes: 'Text'));
      store.save(Item(title: 'Tea', going: true));
      store.toggle(named(store, 'Milk'));
      store.delete(named(store, 'Idea'));
      final before = store.items;

      store = await reopen(store);
      expect(store.items, before);
      expect(titles(store), ['Milk', 'Tea']);
      expect(named(store, 'Milk').section, Section.done);
      expect(named(store, 'Tea').section, Section.going);
      expect(file('items.json.tmp').existsSync(), isFalse);
    });

    test('saved by the first version load, oldest first', () async {
      seed([
        for (final (day, title) in [(3, 'C'), (1, 'A'), (2, 'B'), (4, 'D')])
          Item(
            title: title,
            completed: title == 'B',
            updatedAt: DateTime.utc(2126, 1, day),
          ),
      ]);
      final idea = Item(title: 'x' * 200, notes: 'n', kind: ItemKind.note);
      rewrite('items.json', (item) => item.remove('completedAt'));
      final saved = jsonDecode(file('items.json').readAsStringSync()) as List;
      expect((saved.first as Map).keys, [
        'id', 'title', 'notes', 'completed', 'kind', 'updatedAt', 'deleted', //
      ]);
      final note = jsonDecode(jsonEncode(idea));
      file('items.json').writeAsStringSync(jsonEncode([...saved, note]));

      var store = await open();
      List<String> todos() => [
        for (final item in live(store))
          if (item.isTodo) item.title,
      ];
      expect(todos(), ['A', 'B', 'C', 'D']);
      expect(named(store, 'B').completedAt, DateTime.utc(2126, 1, 2));

      // An edit doesn't move a todo, and a new one goes to the bottom.
      store.save(named(store, 'A').copyWith(title: 'A2'));
      store.save(Item(title: 'E'));
      await syncs(store);
      store = await reopen(store);
      expect(todos(), ['A2', 'B', 'C', 'D', 'E']);
      expect(named(store, 'E').position, 5 * positionStep);

      // The note from back then is still in the file, exactly as it was.
      final items = jsonDecode(file('items.json').readAsStringSync()) as List;
      expect(items.where((item) => (item as Map)['kind'] == 'note'), [note]);
      expect(server.titles, isNot(contains(idea.title)));
    });

    test('are going only while they are open', () async {
      final store = await open();
      final task = Item(title: 'Task');
      store.save(task);
      store.save(Item(title: 'Last'));
      store.setGoing(task, true);
      expect(named(store, 'Task').section, Section.going);
      store.toggle(named(store, 'Task'));
      expect(named(store, 'Task').section, Section.done);
      store.setGoing(named(store, 'Task'), true);
      expect(named(store, 'Task').section, Section.done);
      store.toggle(named(store, 'Task'));
      expect(named(store, 'Task').section, Section.todo);
      expect(named(store, 'Task').completedAt, isNull);
      expect(titles(store), ['Task', 'Last']);

      // Undo of a deletion puts it back where it was.
      store.setGoing(task, true);
      final deleted = named(store, 'Task');
      store.delete(deleted);
      store.save(deleted);
      expect(named(store, 'Task').section, Section.going);
      expect(titles(store), ['Task', 'Last']);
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
    test('are published in list order, going first', () async {
      seed([
        Item(title: 'Second', position: 2),
        Item(title: 'First', position: 1),
        Item(title: 'Going', position: 3, going: true),
        Item(title: 'Done', completed: true),
        Item(title: 'Gone', deleted: true),
        Item(title: 'Note', kind: ItemKind.note),
      ]);
      final calls = <List<String>>[];
      final store = await open(
        onOpenTodos: (todos) =>
            calls.add([for (final todo in todos) todo.title]),
      );
      expect(calls, [
        ['Going', 'First', 'Second'],
      ]);
      store.save(Item(title: 'New'));
      expect(calls.last, ['Going', 'First', 'Second', 'New']);
      store.setGoing(named(store, 'Second'), true);
      expect(calls.last, ['Second', 'Going', 'First', 'New']);
      store.toggle(named(store, 'First'));
      expect(calls.last, ['Second', 'Going', 'New']);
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

  group('done todos', () {
    Item done(String title, Duration ago, {ItemKind kind = ItemKind.todo}) {
      final time = DateTime.now().toUtc().subtract(ago);
      return Item(
        title: title,
        completed: true,
        completedAt: time,
        updatedAt: time,
        kind: kind,
      );
    }

    const almost = Duration(hours: 23, minutes: 59);
    const day = Duration(days: 1);

    test(
      'are deleted after a day, also when that passed while closed',
      () async {
        seed([
          Item(title: 'Open', updatedAt: DateTime.utc(2020)),
          done('Recent', almost),
          done('Old', day),
          done('Old note', day, kind: ItemKind.note),
        ]);
        final store = await open();
        expect(titles(store), unorderedEquals(['Open', 'Recent', 'Old note']));
        expect(store.items, hasLength(4));
      },
    );

    test('are checked on a timer', () async {
      seed([done('Soon', day - const Duration(milliseconds: 200))]);
      final store = await open(
        cleanupInterval: const Duration(milliseconds: 30),
      );
      expect(titles(store), ['Soon']);
      await eventually(() => live(store).isEmpty);
    });

    test('keep their time when edited, and lose it when reopened', () async {
      seed([done('A', almost), done('B', almost)]);
      final store = await open();
      final time = named(store, 'A').completedAt;
      store.save(named(store, 'A').copyWith(title: 'A2'));
      store.toggle(named(store, 'B'));
      store.toggle(named(store, 'B'));
      final reopened = await reopen(store);
      expect(named(reopened, 'A2').completedAt, time);
      expect(
        DateTime.now().difference(named(reopened, 'B').completedAt!),
        lessThan(const Duration(minutes: 1)),
      );
    });

    void backdate(String id, Duration ago) => server.todos[id]!['updated_at'] =
        DateTime.now().toUtc().subtract(ago).toIso8601String();

    test('completed elsewhere count from then', () async {
      final store = await open();
      final a = server.add('A');
      await syncs(store);
      server.edit(a, completed: true);
      backdate(a, almost);
      final b = server.add('B', completed: true);
      backdate(b, day);
      await syncs(store);
      // B is over, but it isn't ours to delete.
      expect(titles(store), ['A']);
      expect(
        named(store, 'A').completedAt,
        DateTime.parse(server.todos[a]!['updated_at']! as String),
      );
      store.clearDone();
      await syncs(store);
      expect(server.titles, ['A', 'B']);

      backdate(a, day);
      server.edit(a, completed: false);
      await syncs(store);
      server.edit(a, completed: true);
      backdate(a, day);
      await syncs(store);
      store.clearDone();
      await syncs(store);
      expect(server.titles, ['B']);
    });

    test('that were reopened elsewhere come back', () async {
      var store = await open();
      final id = server.add('A', completed: true);
      await syncs(store);
      await store.flush();
      rewrite(
        'items.json',
        (item) => item['completedAt'] = '2020-01-01T00:00Z',
      );
      server.edit(id, completed: false, going: true);

      store = await open();
      expect(live(store), isEmpty);
      await syncs(store);
      expect(named(store, 'A').section, Section.going);
      expect(server.count('DELETE'), 0);
    });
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
      expect(server.log, ['GET /api/todos', 'POST /api/todos']);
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
        server.after = (request) {
          if (request.method != 'POST') return;
          server.after = null;
          change(store);
        };
        await store.sync();
        expect(server.log, ['GET /api/todos', 'POST /api/todos']);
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

  group('order and going', () {
    test('sync both ways', () async {
      final store = await open();
      final a = server.add('A');
      final b = server.add('B', going: true);
      server.add('C');
      await syncs(store);
      expect(titles(store), ['A', 'B', 'C']);
      expect(named(store, 'B').going, isTrue);

      server.edit(a, position: 10 * positionStep, going: true);
      await syncs(store);
      expect(titles(store), ['B', 'C', 'A']);
      expect(named(store, 'A').going, isTrue);
      expect(server.bodies, isEmpty);

      store.setGoing(named(store, 'B'), false);
      store.save(named(store, 'C').copyWith(position: 1));
      store.save(Item(title: 'D', going: true));
      await syncs(store);
      expect(
        server.bodies,
        unorderedEquals([
          {'going': false},
          {'position': 1},
          {'title': 'D', 'going': true, 'position': 11 * positionStep},
        ]),
      );
      expect(server.todos[b]!['going'], isFalse);
      expect(server.ordered, ['C', 'B', 'A', 'D']);
      expect(titles(store), server.ordered);

      server.bodies.clear();
      await syncs(await reopen(store));
      expect(server.bodies, isEmpty);
    });

    test('new todos keep their order', () async {
      final store = await open();
      for (final title in ['A', 'B', 'C']) {
        store.save(Item(title: title));
      }
      await syncs(store);
      expect(server.ordered, ['A', 'B', 'C']);
    });

    test('equal positions are ordered by the server id', () async {
      final store = await open();
      for (final title in ['B', 'A', 'C']) {
        store.save(Item(title: title, position: 5));
      }
      store.save(Item(title: 'Unsent', position: 5));
      server.before = (request) =>
          request.body.contains('Unsent') ? FakeServer.error(400, 'No') : null;
      await store.sync();
      expect(server.ordered, ['B', 'A', 'C']);
      expect(titles(store), ['B', 'A', 'C', 'Unsent']);
    });

    test('merge field by field with edits made elsewhere', () async {
      final store = await open();
      final a = server.add('A');
      final b = server.add('B', going: true);
      final c = server.add('C');
      await syncs(store);
      server.edit(a, title: 'A2', position: 9 * positionStep);
      server.edit(b, title: 'B2');
      server.edit(c, completed: true);
      store.setGoing(named(store, 'A'), true);
      store.toggle(named(store, 'B'));
      store.setGoing(named(store, 'C'), true);
      await syncs(store);
      expect(
        server.bodies,
        unorderedEquals([
          {'going': true},
          {'completed': true},
        ]),
      );
      expect(server.ordered, ['B2', 'C', 'A2']);
      expect(titles(store), server.ordered);
      expect(named(store, 'A2').section, Section.going);
      expect(named(store, 'B2').section, Section.done);
      expect(named(store, 'C').section, Section.done);
    });

    test('an edit during a sync reverts nothing else', () async {
      final store = await open();
      final a = server.add('A');
      server.add('B');
      await syncs(store);
      server.edit(a, going: true, position: 9 * positionStep);
      server.after = (_) {
        server.after = null;
        store.save(named(store, 'A').copyWith(title: 'A2'));
      };
      await syncs(store);
      await syncs(store);
      expect(server.bodies, [
        {'title': 'A2'},
      ]);
      expect(server.ordered, ['B', 'A2']);
      expect(titles(store), server.ordered);
      expect(named(store, 'A2').going, isTrue);
    });

    test('a rejected title holds back only itself', () async {
      final store = await open();
      final a = server.add('A');
      await syncs(store);
      server.edit(a, completed: true);
      store.save(named(store, 'A').copyWith(title: 'A\u0007'));
      await store.sync();
      await store.sync();
      expect(store.status, contains('rejected'));
      expect(named(store, 'A\u0007').completed, isTrue);
      expect(server.bodies, everyElement({'title': 'A\u0007'}));
    });

    test('a sync that dies after sending reverts nothing', () async {
      var store = await open();
      final a = server.add('A');
      server.add('B');
      await syncs(store);
      server.edit(a, title: 'A2', position: 9 * positionStep);
      store.setGoing(named(store, 'A'), true);
      store.setGoing(named(store, 'B'), true);
      var patches = 0;
      server.before = (request) => request.method == 'PATCH' && ++patches == 2
          ? FakeServer.error(500, 'Down')
          : null;
      await store.sync();
      expect(store.status, contains('Down'));
      server.before = null;
      store = await reopen(store);
      await syncs(store);
      expect(server.bodies, everyElement({'going': true}));
      expect(server.ordered, ['B', 'A2']);
      expect(titles(store), server.ordered);
    });

    for (final era in [Era.old, Era.migrated]) {
      test('a server without them still works (${era.name})', () async {
        server.era = era;
        final store = await open();
        final a = server.add('A');
        server.add('B');
        await syncs(store);
        expect(titles(store), ['A', 'B']);
        store.setGoing(named(store, 'A'), true);
        store.save(Item(title: 'C', going: true));
        store.save(named(store, 'B').copyWith(title: 'B2'));
        await syncs(store);
        await syncs(store);
        expect(server.bodies, [
          {'title': 'B2'},
          {'title': 'C'},
        ]);
        expect(titles(store), ['A', 'B2', 'C']);
        expect(named(store, 'A').going, isTrue);
        expect(named(store, 'C').going, isTrue);

        // Going is local there, but completion still ends it.
        server.edit(a, completed: true);
        await syncs(store);
        expect(named(store, 'A').section, Section.done);
      });
    }

    test('after an upgrade the server decides, but started stays', () async {
      server.era = Era.old;
      var store = await open();
      for (final title in ['A', 'B', 'C']) {
        server.add(title);
      }
      await syncs(store);
      store.setGoing(named(store, 'B'), true);
      await syncs(store);

      server
        ..era = Era.current
        ..edit(server.named('A')['id']! as String, position: 9 * positionStep)
        ..edit(server.named('C')['id']! as String, going: true);
      store = await reopen(store);
      await syncs(store);
      await syncs(store);
      expect(server.bodies, [
        {'going': true},
      ]);
      expect(server.ordered, ['B', 'C', 'A']);
      expect(titles(store), server.ordered);
      expect(named(store, 'C').going, isTrue);
    });

    test('files of the first version meet an upgraded server', () async {
      var store = await open();
      final a = server.add('A');
      server.add('B');
      await syncs(store);
      await store.flush();
      void strip(Map<String, dynamic> entry) => entry
        ..remove('going')
        ..remove('position');
      rewrite('items.json', strip);
      rewrite('todo-sync.json', strip);
      server.edit(a, position: 9 * positionStep, going: true);

      store = await open();
      await syncs(store);
      expect(server.bodies, isEmpty);
      expect(titles(store), ['B', 'A']);
      expect(named(store, 'A').going, isTrue);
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
