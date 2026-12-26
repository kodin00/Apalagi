import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const writeKey = 'write-key-write-key-write-key';
const readKey = 'read-key-read-key-read-key';

/// todo-worker/worker.js in memory.
class FakeServer {
  FakeServer({this.host = 'todo.test'});

  final String host;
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

  String add(String title, {bool completed = false}) {
    final time = _now();
    final id = '00000000-0000-4000-8000-${'$_ids'.padLeft(12, '0')}';
    todos[id] = {
      'id': id,
      'title': title,
      'completed': completed,
      'created_at': time,
      'updated_at': time,
    };
    return id;
  }

  void edit(String id, {String? title, bool? completed}) => todos[id]!.addAll({
    'title': ?title,
    'completed': ?completed,
    'updated_at': _now(),
  });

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
        'POST' => _json(todos[add(_title(_body(request)['title']))]!, 201),
        'PATCH' => _patch(id!, _body(request)),
        'DELETE' =>
          todos.remove(id) == null
              ? error(404, 'Task not found')
              : http.Response('', 204),
        _ when id != null =>
          todos[id] == null ? error(404, 'Task not found') : _json(todos[id]!),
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
    return jsonDecode(request.body) as Map<String, Object?>;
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
    if (title == null && completed == null) {
      return error(400, 'Send a title or completed value');
    }
    if (!todos.containsKey(id)) return error(404, 'Task not found');
    edit(id, title: title, completed: completed);
    return _json(todos[id]!);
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
      'todos': rest.take(limit).toList(),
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
