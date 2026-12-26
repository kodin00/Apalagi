import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../item.dart';
import '../store.dart';
import 'todo_client.dart';

const defaultServerUrl = 'https://todo.addinsatria.com';

const _itemsFile = 'items.json';
const _recordsFile = 'todo-sync.json';
const _keyName = 'writeKey';

/// How long completed todos stay in Done, as in Kantui.
const _doneFor = Duration(days: 1);

/// The largest position the server accepts.
const _maxPosition = (1 << 53) - 1;

class AppStore extends Store {
  AppStore._(
    this._directory,
    this._http,
    this._keyStorage,
    this._preferences,
    this._onOpenTodos,
    this._syncDelay,
    this._requestTimeout,
  );

  /// Loads the saved state. The store closes [client] when it is disposed.
  static Future<AppStore> open({
    void Function(List<String> titles)? onOpenTodos,
    Directory? directory,
    http.Client? client,
    FlutterSecureStorage keyStorage = const FlutterSecureStorage(),
    SharedPreferencesAsync? preferences,
    Duration syncDelay = const Duration(seconds: 1),
    Duration cleanupInterval = const Duration(minutes: 10),
    Duration requestTimeout = const Duration(seconds: 30),
  }) async {
    final store = AppStore._(
      directory ?? await getApplicationSupportDirectory(),
      client ?? http.Client(),
      keyStorage,
      preferences ?? SharedPreferencesAsync(),
      onOpenTodos,
      syncDelay,
      requestTimeout,
    );
    await store._load();
    store._publishOpenTodos();
    store.clearDone();
    store._cleanup = Timer.periodic(cleanupInterval, (_) => store.clearDone());
    return store;
  }

  final Directory _directory;
  final http.Client _http;
  final FlutterSecureStorage _keyStorage;
  final SharedPreferencesAsync _preferences;
  final void Function(List<String> titles)? _onOpenTodos;
  final Duration _syncDelay;
  final Duration _requestTimeout;

  final Map<String, Item> _items = {};

  /// Server URL -> item id -> the todo as that server last returned it.
  final Map<String, Map<String, TodoRecord>> _records = {};

  bool _syncEnabled = false;
  String _serverUrl = defaultServerUrl;
  String _writeKey = '';
  bool _syncing = false;
  DateTime? _lastSynced;
  String _syncStatus = '';

  /// Storage problems by topic. Kept apart so a sync can't hide them.
  final Map<String, String> _notices = {};

  final _files = _Queue();
  final _settings = _Queue();

  /// Unreadable files that must be moved aside before they are written.
  final Set<String> _unreadable = {};

  late final Timer _cleanup;
  Timer? _pendingSync;
  Future<void>? _running;
  int _revision = 0;
  bool _disposed = false;

  @override
  List<Item> get items {
    final records = _records['${parseServerUrl(_serverUrl)}'];
    // Two devices can pick the same position; the server's id decides then.
    // Todos the server doesn't know yet go last.
    final order = [
      for (final item in _items.values)
        (
          item.position ?? _maxPosition,
          records?[item.id]?.id ?? '~${item.id}',
          item,
        ),
    ];
    order.sort((a, b) {
      final byPosition = a.$1.compareTo(b.$1);
      return byPosition != 0 ? byPosition : a.$2.compareTo(b.$2);
    });
    return List.unmodifiable([for (final (_, _, item) in order) item]);
  }

  int get _nextPosition => min(
    _maxPosition,
    _items.values.fold(0, (last, item) => max(last, item.position ?? 0)) +
        positionStep,
  );
  @override
  bool get syncEnabled => _syncEnabled;
  @override
  String get serverUrl => _serverUrl;
  @override
  String get writeKey => _writeKey;
  @override
  bool get syncing => _syncing;
  @override
  DateTime? get lastSynced => _lastSynced;
  @override
  String get status =>
      [..._notices.values, if (_syncStatus.isNotEmpty) _syncStatus].join('\n');

  /// Completes when everything changed so far is on disk.
  @visibleForTesting
  Future<void> flush() => Future.wait([_files.tail, _settings.tail]);

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _cleanup.cancel();
    _pendingSync?.cancel();
    _http.close();
    super.dispose();
  }

  // Loading

  Future<void> _load() async {
    try {
      _syncEnabled = await _preferences.getBool('syncEnabled') ?? false;
      _serverUrl = await _preferences.getString('serverUrl') ?? _serverUrl;
      _lastSynced = DateTime.tryParse(
        await _preferences.getString('lastSynced') ?? '',
      );
    } catch (_) {
      _notices['settings'] = 'Could not read your settings.';
    }
    try {
      _writeKey = await _keyStorage.read(key: _keyName) ?? '';
    } catch (_) {
      _notices['key'] = 'Could not read your access key.';
    }

    final itemsRead = await _read(_itemsFile, (json) {
      final items = [
        for (final item in json as List)
          Item.fromJson(item as Map<String, dynamic>),
      ];
      _items.addAll({for (final item in items) item.id: item});
      // Files from before there were positions: oldest first, as in Kantui.
      final unplaced = [
        for (final item in items)
          if (item.isTodo && item.position == null) item,
      ]..sort((a, b) => a.updatedAt.compareTo(b.updatedAt));
      for (final (index, item) in unplaced.indexed) {
        _items[item.id] = item.copyWith(position: (index + 1) * positionStep);
      }
    });
    if (!itemsRead) {
      _notices['items'] = 'Could not read saved items.';
      try {
        final backup = await _moveAside(_itemsFile);
        _notices['items'] =
            'Could not read saved items. The old file was kept as $backup.';
      } catch (_) {
        // The next write tries again, and fails rather than overwrite it.
      }
    }

    final recordsRead = await _read(_recordsFile, (json) {
      final records = (json as Map<String, dynamic>).map(
        (url, todos) => MapEntry(
          url,
          (todos as Map<String, dynamic>).map(
            (id, todo) =>
                MapEntry(id, TodoRecord.fromJson(todo as Map<String, dynamic>)),
          ),
        ),
      );
      _records.addAll(records);
    });
    if (!recordsRead) {
      _syncEnabled = false;
      _notices['records'] =
          'Could not read the sync history, so sync is off. '
          'Turning it on again may duplicate todos.';
      try {
        // Off must be saved first: without this file the next launch can't
        // tell that the history was lost.
        await _preferences.setBool('syncEnabled', false);
        await _moveAside(_recordsFile);
      } catch (_) {}
    }
  }

  /// Returns false when the file exists but can't be used.
  Future<bool> _read(String name, void Function(Object? json) use) async {
    try {
      final file = _file(name);
      if (await file.exists()) use(jsonDecode(await file.readAsString()));
      return true;
    } catch (_) {
      _unreadable.add(name);
      return false;
    }
  }

  // Saving

  File _file(String name) => File('${_directory.path}/$name');

  Future<String> _moveAside(String name) async {
    final stamp = DateTime.now().toUtc().microsecondsSinceEpoch;
    final backup = name.replaceFirst('.json', '.unreadable-$stamp.json');
    await _file(name).rename(_file(backup).path);
    _unreadable.remove(name);
    return backup;
  }

  Future<void> _write(String name, Object json) {
    final text = jsonEncode(json);
    return _files.add(() async {
      await _directory.create(recursive: true);
      if (_unreadable.contains(name)) await _moveAside(name);
      final temporary = _file('$name.tmp');
      await temporary.writeAsString(text, flush: true);
      await temporary.rename(_file(name).path);
    });
  }

  Future<void> _writeItems() => _write(_itemsFile, _items.values.toList());

  Future<void> _writeRecords() => _write(_recordsFile, _records);

  /// Runs [job] and shows [problem] for as long as [topic] keeps failing.
  Future<void> _guard(String topic, String problem, Future<void> job) async {
    try {
      await job;
      if (_notices.remove(topic) != null) notifyListeners();
    } catch (_) {
      _notices[topic] = problem;
      notifyListeners();
    }
  }

  void _saveSetting(Future<void> Function() write) => unawaited(
    _guard('settings', 'Could not save your settings.', _settings.add(write)),
  );

  // Items

  void _change(Iterable<Item> changed) {
    for (final item in changed) {
      _items[item.id] = item;
    }
    _revision++;
    unawaited(_guard('save', 'Could not save items.', _writeItems()));
    _publishOpenTodos();
    notifyListeners();
    scheduleSync();
  }

  void _publishOpenTodos() {
    final callback = _onOpenTodos;
    if (callback == null) return;
    final todos = items.where((item) => item.isTodo && !item.deleted);
    try {
      // The type says void, but the callback may still return a Future, and
      // its error would otherwise go unhandled.
      final result = (callback as Object? Function(List<String>))([
        for (final section in [Section.going, Section.todo])
          for (final item in todos)
            if (item.section == section) item.title,
      ]);
      if (result is Future) result.ignore();
    } catch (_) {
      // The widget is optional.
    }
  }

  @override
  void clearDone() {
    final now = DateTime.now().toUtc();
    final done = [
      for (final item in _items.values)
        if (item.isTodo && !item.deleted && _isOld(item.completedAt, now))
          item.copyWith(deleted: true, updatedAt: now),
    ];
    if (done.isNotEmpty) _change(done);
  }

  static bool _isOld(DateTime? completedAt, DateTime now) =>
      completedAt != null && now.difference(completedAt) >= _doneFor;

  @override
  void save(Item item) {
    final problem = titleProblem(item.title);
    if (problem != null) {
      if (item.title.trim().isNotEmpty) _say(problem);
      return;
    }
    _change([
      item.copyWith(
        title: item.title.trim(),
        position: item.position ?? _nextPosition,
        updatedAt: DateTime.now().toUtc(),
      ),
    ]);
  }

  // These start from the stored item: the caller's copy may be stale, and its
  // title may be one that save() rejects.
  @override
  void toggle(Item item) {
    final stored = _items[item.id];
    if (stored == null) return;
    _change([
      stored.copyWith(
        completed: !item.completed,
        deleted: item.deleted,
        updatedAt: DateTime.now().toUtc(),
      ),
    ]);
  }

  @override
  void setGoing(Item item, bool going) {
    final stored = _items[item.id];
    if (stored == null || stored.completed || stored.going == going) return;
    _change([stored.copyWith(going: going, updatedAt: DateTime.now().toUtc())]);
  }

  @override
  void delete(Item item) {
    final stored = _items[item.id];
    if (stored == null || stored.deleted) return;
    _change([
      stored.copyWith(deleted: true, updatedAt: DateTime.now().toUtc()),
    ]);
  }

  // Settings

  @override
  void setSyncEnabled(bool value) {
    _syncEnabled = value;
    _saveSetting(() => _preferences.setBool('syncEnabled', value));
    notifyListeners();
    scheduleSync();
  }

  @override
  void setServerUrl(String value) {
    _serverUrl = value;
    _saveSetting(() => _preferences.setString('serverUrl', value));
    notifyListeners();
    scheduleSync();
  }

  @override
  void setWriteKey(String value) {
    _writeKey = value;
    unawaited(
      _guard(
        'key',
        'Could not save your access key.',
        _settings.add(
          () => value.isEmpty
              ? _keyStorage.delete(key: _keyName)
              : _keyStorage.write(key: _keyName, value: value),
        ),
      ),
    );
    notifyListeners();
    scheduleSync();
  }

  // Sync

  void _say(String message) {
    _syncStatus = message;
    notifyListeners();
  }

  @override
  void scheduleSync() {
    _pendingSync?.cancel();
    if (_disposed || !_syncEnabled) return;
    _pendingSync = Timer(_syncDelay, () => unawaited(sync()));
  }

  /// Joins the running sync, if there is one.
  @override
  Future<void> sync() =>
      _running ??= _sync().whenComplete(() => _running = null);

  Future<void> _sync() async {
    if (_disposed || !_syncEnabled) return;
    final server = parseServerUrl(_serverUrl);
    if (server == null) {
      return _say('Enter a valid HTTPS base URL in Settings.');
    }
    final key = _writeKey.trim();
    if (key.isEmpty) return _say('Enter your TODO_WRITE_KEY in Settings.');

    _pendingSync?.cancel();
    final (url, rawKey, revision) = (_serverUrl, _writeKey, _revision);
    bool sameServer() => _serverUrl == url && _writeKey == rawKey;
    bool current() => !_disposed && _syncEnabled && sameServer();

    _syncing = true;
    notifyListeners();
    try {
      final status = await _exchange(
        TodoClient(_http, server, key, timeout: _requestTimeout),
        _records.putIfAbsent('$server', () => {}),
        () => current() ? null : throw const _Superseded(),
      );
      final now = _lastSynced = DateTime.now().toUtc();
      _saveSetting(
        () => _preferences.setString('lastSynced', now.toIso8601String()),
      );
      _syncStatus = status;
    } on _Superseded {
      // The settings changed; the sync scheduled below uses the new ones.
    } catch (error) {
      if (current()) {
        _syncStatus = switch (error) {
          TodoException() => 'Sync failed: $error',
          FileSystemException() =>
            'Sync failed: could not save the result on this device.',
          _ => 'Sync failed: unexpected ${error.runtimeType}.',
        };
      }
    } finally {
      _syncing = false;
      notifyListeners();
      if (_revision != revision || !sameServer()) scheduleSync();
    }
  }

  /// Fetches the server's todos, sends local changes, then applies remote ones.
  /// [records] belongs to this server, so it is updated even when [check] is
  /// about to stop the sync.
  Future<String> _exchange(
    TodoClient client,
    Map<String, TodoRecord> records,
    void Function() check,
  ) async {
    final snapshot = {
      for (final item in _items.values)
        if (item.isTodo) item.id: item,
    };
    final rejected = <String, String>{};

    final remote = {for (final todo in await client.list()) todo.id: todo};
    final unlisted = [
      for (final record in records.values)
        if (!remote.containsKey(record.id)) record.id,
    ];
    for (final id in unlisted) {
      check();
      final todo = await client.find(id);
      if (todo != null) remote[id] = todo;
    }

    for (final local in snapshot.values) {
      check();
      try {
        await _push(client, records, remote, local, check);
      } on TodoException catch (error) {
        final id = records[local.id]?.id;
        if (error.code == 400 || error.code == 413) {
          rejected[local.id] = '"${local.title}" (${error.message})';
        } else if (error.code != 404 ||
            id == null ||
            await client.find(id) != null) {
          rethrow;
        } else {
          remote.remove(id);
        }
      }
    }
    check();

    // A server without positions lists by age, and will start from these
    // positions when it is upgraded.
    final aged = remote.values.where((todo) => todo.position == null).toList()
      ..sort((a, b) {
        final byAge = a.createdAt.compareTo(b.createdAt);
        return byAge != 0 ? byAge : a.id.compareTo(b.id);
      });
    final positions = {
      for (final todo in remote.values) todo.id: ?todo.position,
      for (final (index, todo) in aged.indexed)
        todo.id: (index + 1) * positionStep,
    };

    // The files can't be written together. In this order an app that is killed
    // in between never uploads a todo twice or reverts a remote change:
    // new identities, then items, then the other records.
    final itemIds = {
      for (final MapEntry(:key, :value) in records.entries) value.id: key,
    };
    final now = DateTime.now().toUtc();
    final added = <Item>[];
    for (final todo in remote.values) {
      final itemId = itemIds[todo.id];
      if (itemId != null && _items.containsKey(itemId)) continue;
      // Kantui leaves these alone too. Adding one would only delete it from
      // the server at the next cleanup.
      if (todo.completed && _isOld(todo.updatedAt, now)) continue;
      final item = Item(
        id: itemId,
        title: todo.title,
        completed: todo.completed,
        going: todo.going ?? false,
        position: positions[todo.id],
        updatedAt: todo.updatedAt,
      );
      records[item.id] = todo;
      added.add(item);
    }
    if (added.isNotEmpty) {
      await _writeRecords();
      check();
    }

    for (final item in added) {
      _items[item.id] = item;
    }
    for (final MapEntry(key: id, value: record) in records.entries.toList()) {
      final todo = remote[record.id];
      final item = _items[id];
      final sent = snapshot[id];
      if (item != null && sent != null) {
        if (todo != null) {
          _items[id] = _merge(
            item,
            rejected.containsKey(id)
                ? sent.copyWith(
                    title: record.title,
                    completed: record.completed,
                    going: record.going,
                    position: record.position,
                  )
                : sent,
            todo.copyWith(position: positions[todo.id]),
          );
        } else if (identical(item, sent)) {
          _items[id] = item.copyWith(deleted: true);
        }
      }
      if (todo == null) {
        records.remove(id);
      } else {
        records[id] = todo;
      }
    }
    _publishOpenTodos();
    notifyListeners();
    await _writeItems();
    await _writeRecords();
    check();

    return rejected.isEmpty
        ? 'Everything is up to date.'
        : 'Synced, except what the server rejected: '
              '${rejected.values.join(', ')}';
  }

  /// [item] with every value that still equals the one in [settled] replaced by
  /// the server's. The other values are edits that still have to be sent.
  static Item _merge(Item item, Item settled, TodoRecord todo) => item.copyWith(
    title: serverTitle(item.title) == serverTitle(settled.title)
        ? todo.title
        : null,
    completed: item.completed == settled.completed ? todo.completed : null,
    going: item.going == settled.going ? todo.going : null,
    position: item.position == settled.position ? todo.position : null,
    updatedAt: todo.updatedAt,
    // Still there, so it was reopened elsewhere: see _push.
    deleted: item.deleted == settled.deleted ? false : null,
  );

  /// Sends what changed in [local] since the last sync, and updates [remote]
  /// with the answer.
  Future<void> _push(
    TodoClient client,
    Map<String, TodoRecord> records,
    Map<String, TodoRecord> remote,
    Item local,
    void Function() check,
  ) async {
    var record = records[local.id];
    if (record == null) {
      if (local.deleted) return;
      final ordered = remote.values.every((todo) => todo.position != null);
      record = records[local.id] = await client.create(
        local.title,
        going: ordered ? local.going : null,
        position: ordered ? local.position : null,
      );
      remote[record.id] = record;
      // Saved at once, so a failure from here on can't create it again.
      await _writeRecords();
      check();
    }
    final todo = remote[record.id];
    if (todo == null) return;
    if (local.deleted) {
      // A finished todo that was reopened elsewhere comes back instead.
      if (record.completed && !todo.completed) return;
      await client.delete(record.id);
      remote.remove(record.id);
      records.remove(local.id);
      return _writeRecords();
    }

    // Null when there is nothing to send, or nobody to take it.
    T? edit<T>(T mine, T? before, T? theirs) =>
        before == null || theirs == null || mine == before || mine == theirs
        ? null
        : mine;
    final title = edit(
      serverTitle(local.title),
      serverTitle(record.title),
      serverTitle(todo.title),
    );
    final completed = edit(local.completed, record.completed, todo.completed);
    // Without an earlier value a started todo is an edit, but a position isn't:
    // the app itself never moves todos.
    final going = completed ?? todo.completed
        ? null
        : edit(local.going, record.going ?? false, todo.going);
    final position = edit(local.position, record.position, todo.position);
    if ((title ?? completed ?? going ?? position) == null) return;

    remote[record.id] = await client.update(
      record.id,
      title: title,
      completed: completed,
      going: going,
      position: position,
    );
    // Only what was sent. The rest of the answer isn't in the items yet, and
    // would pass for local edits if the sync ended here.
    records[local.id] = record.copyWith(
      title: title,
      completed: completed,
      going: completed == true && record.going != null ? false : going,
      position: position,
    );
    await _writeRecords();
  }
}

/// The server, key or switch changed while a sync was running.
class _Superseded implements Exception {
  const _Superseded();
}

/// Runs jobs one at a time, in order, whether or not earlier ones failed.
class _Queue {
  Future<void> tail = Future.value();

  Future<void> add(Future<void> Function() job) {
    final result = tail.then((_) => job());
    tail = result.then((_) {}, onError: (_) {});
    return result;
  }
}
