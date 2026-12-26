import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:apalagi/item.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const writeKey = 'write-key-write-key-write-key';
const readKey = 'read-key-read-key-read-key';

/// What the server knows about "going" and "position".
enum Era {
  /// Nothing.
  old,

  /// The columns exist, but the worker only returns them, as they are.
  migrated,
  current,
}

/// todo-worker/worker.js in memory.
class FakeServer {
  FakeServer({this.host = 'todo.test'});

  final String host;
  Era era = Era.current;
  final Map<String, Map<String, Object>> todos = {};

  /// 'METHOD /path' of every request.
  final List<String> log = [];

  /// Runs before a request is handled; a returned response replaces it.
  FutureOr<http.Response?> Function(http.Request request)? before;

  /// Runs after a request is handled, before the app sees the response.
  FutureOr<void> Function(http.Request request)? after;

  int _ids = 0;

  /// Strictly increasing, and later than any edit made before the call.
  String _now() => DateTime.now()
      .toUtc()
      .add(Duration(microseconds: ++_ids))
      .toIso8601String();

  String get url => 'https://$host';

  int count(String method) =>
      log.where((line) => line.startsWith('$method ')).length;

  List<String> get titles => [
    for (final todo in todos.values) todo['title']! as String,
  ];

  /// Bodies of the POSTs and PATCHes.
  final List<Map<String, Object?>> bodies = [];

  /// Titles in list order.
  List<String> get ordered {
    int position(Map<String, Object> todo) => todo['position']! as int;
    final rows = todos.values.toList()
      ..sort((a, b) {
        final byPosition = position(a).compareTo(position(b));
        return byPosition != 0
            ? byPosition
            : '${a['id']}'.compareTo('${b['id']}');
      });
    return [for (final todo in rows) todo['title']! as String];
  }

  String add(
    String title, {
    bool completed = false,
    bool going = false,
    int? position,
  }) {
    final last = todos.values.fold(
      0,
      (last, todo) => max(last, todo['position']! as int),
    );
    final time = _now();
    final id = '00000000-0000-4000-8000-${'$_ids'.padLeft(12, '0')}';
    todos[id] = {
      'id': id,
      'title': title,
      'completed': completed,
      'going': going && !completed,
      'position': position ?? last + positionStep,
      'created_at': time,
      'updated_at': time,
    };
    return id;
  }

  void edit(
    String id, {
    String? title,
    bool? completed,
    bool? going,
    int? position,
  }) {
    final todo = todos[id]!
      ..addAll({
        'title': ?title,
        'completed': ?completed,
        'going': ?going,
        'position': ?position,
        'updated_at': _now(),
      });
    if (todo['completed'] == true) todo['going'] = false;
  }

  /// [todo] as this era of the worker returns it.
  Map<String, Object> _row(Map<String, Object> todo) => switch (era) {
    Era.old => {...todo}..removeWhere((key, _) => _newFields.contains(key)),
    Era.migrated => {...todo, 'going': todo['going'] == true ? 1 : 0},
    Era.current => todo,
  };

  static const _newFields = ['going', 'position'];

  Map<String, Object> named(String title) =>
      todos.values.singleWhere((todo) => todo['title'] == title);

  late final http.Client client = MockClient((request) async {
    log.add('${request.method} ${request.url.path}');
    final early = await before?.call(request);
    if (early != null) return early;
    final response = _handle(request);
    await after?.call(request);
    return response;
  });

  static http.Response error(int status, String message) =>
      _json({'error': message}, status);

  static http.Response _json(Object body, [int status = 200]) => http.Response(
    jsonEncode(body),
    status,
    headers: {'content-type': 'application/json'},
  );

  http.Response _handle(http.Request request) {
    if (request.url.host != host) return error(500, 'Wrong host');
    if (!request.url.isScheme('https')) return error(400, 'Use HTTPS');
    final match = RegExp(r'^/api/todos(?:/([0-9a-f-]{36}))?$')
        .firstMatch(request.url.path);
    if (match == null) return error(404, 'Not found');
    final id = match[1];

    final token = RegExp(r'^Bearer ([\w-]{20,128})$')
        .firstMatch(request.headers['Authorization'] ?? '')?[1];
    if (token != writeKey && token != readKey) {
      return error(401, 'A valid bearer key is required');
    }
    final method = request.method;
    final allowed = id == null ? ['GET', 'POST'] : ['GET', 'PATCH', 'DELETE'];
    if (!allowed.contains(method)) return error(405, 'Method not allowed');
    if (method != 'GET' && token != writeKey) {
      return error(403, 'A write key is required');
    }
    try {
      return switch (method) {
        'POST' => _post(_body(request)),
        'PATCH' => _patch(id!, _body(request)),
        'DELETE' =>
          todos.remove(id) == null
              ? error(404, 'Task not found')
              : http.Response('', 204),
        _ when id != null =>
          todos[id] == null
              ? error(404, 'Task not found')
              : _json(_row(todos[id]!)),
        _ => _list(request.url.queryParameters),
      };
    } on _BadRequest catch (bad) {
      return error(bad.status, bad.message);
    }
  }

  Map<String, Object?> _body(http.Request request) {
    if (request.headers['Content-Type'] != 'application/json') {
      throw const _BadRequest(415, 'Send application/json');
    }
    if (request.bodyBytes.length > 4096) {
      throw const _BadRequest(413, 'Request body is too large');
    }
    final body = jsonDecode(request.body) as Map<String, Object?>;
    bodies.add(body);
    return era == Era.current
        ? body
        : ({...body}..removeWhere((key, _) => _newFields.contains(key)));
  }

  http.Response _post(Map<String, Object?> body) {
    final id = add(
      _title(body['title']),
      going: body['going'] as bool? ?? false,
      position: body['position'] as int?,
    );
    return _json(_row(todos[id]!), 201);
  }

  String _title(Object? value) {
    if (value is! String) throw const _BadRequest(400, 'A title is required');
    final title = value.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (title.isEmpty ||
        title.length > 160 ||
        RegExp(r'[\p{Cc}\p{Cs}]', unicode: true).hasMatch(title)) {
      throw const _BadRequest(
        400,
        'Title must contain 1 to 160 printable characters',
      );
    }
    return title;
  }

  http.Response _patch(String id, Map<String, Object?> body) {
    final title = body.containsKey('title') ? _title(body['title']) : null;
    final completed = body['completed'] as bool?;
    final going = body['going'] as bool?;
    final position = body['position'] as int?;
    if ((title ?? completed ?? going ?? position) == null) {
      return error(400, 'Send a title, completed, going or position value');
    }
    if (!todos.containsKey(id)) return error(404, 'Task not found');
    edit(
      id,
      title: title,
      completed: completed,
      going: going,
      position: position,
    );
    return _json(_row(todos[id]!));
  }

  http.Response _list(Map<String, String> query) {
    final limit = int.parse(query['limit'] ?? '50');
    final offset = int.parse(query['offset'] ?? '0');
    int rank(Map<String, Object> todo) => todo['completed'] == true ? 1 : 0;
    final rows = todos.values.toList()
      ..sort((a, b) {
        final byDone = rank(a) - rank(b);
        if (byDone != 0) return byDone;
        return '${b['created_at']}${b['id']}'.compareTo(
          '${a['created_at']}${a['id']}',
        );
      });
    final rest = rows.skip(offset);
    return _json({
      'todos': rest.take(limit).map(_row).toList(),
      'next_offset': rest.length > limit ? offset + limit : null,
    });
  }
}

class _BadRequest implements Exception {
  const _BadRequest(this.status, this.message);
  final int status;
  final String message;
}

class FakePreferences extends Fake implements SharedPreferencesAsync {
  final Map<String, Object> values = {};

  @override
  Future<bool?> getBool(String key) async => values[key] as bool?;
  @override
  Future<String?> getString(String key) async => values[key] as String?;
  @override
  Future<void> setBool(String key, bool value) async => values[key] = value;
  @override
  Future<void> setString(String key, String value) async => values[key] = value;
}

Directory temporaryDirectory() {
  final directory = Directory.systemTemp.createTempSync('apalagi');
  addTearDown(() => directory.deleteSync(recursive: true));
  return directory;
}

Future<void> eventually(bool Function() condition) async {
  final watch = Stopwatch()..start();
  while (!condition()) {
    if (watch.elapsed > const Duration(seconds: 5)) fail('Timed out waiting');
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
}
