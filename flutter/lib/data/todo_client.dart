import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

/// A todo as the server knows it.
class TodoRecord {
  const TodoRecord({
    required this.id,
    required this.title,
    required this.completed,
    required this.going,
    required this.position,
    required this.createdAt,
    required this.updatedAt,
  });

  factory TodoRecord.fromJson(Map<String, dynamic> json) {
    final id = json['id'] as String;
    if (!_uuid.hasMatch(id)) throw const FormatException('Invalid id');
    // An old server on an already migrated database returns the bare columns,
    // with a number here, but doesn't accept changes to them.
    final going = json['going'];
    final updatedAt = json['updated_at'] as String;
    return TodoRecord(
      id: id.toLowerCase(),
      title: json['title'] as String,
      completed: json['completed'] as bool,
      going: going is bool ? going : null,
      position: going is bool ? json['position'] as int : null,
      createdAt: DateTime.parse(json['created_at'] as String? ?? updatedAt),
      updatedAt: DateTime.parse(updatedAt).toUtc(),
    );
  }

  static final _uuid = RegExp(r'^[0-9a-fA-F-]{36}$');

  final String id;
  final String title;
  final bool completed;

  /// Null, like [position], when the server doesn't support it.
  final bool? going;
  final int? position;

  /// Only right in answers from the server; it isn't saved.
  final DateTime createdAt;
  final DateTime updatedAt;

  TodoRecord copyWith({
    String? title,
    bool? completed,
    bool? going,
    int? position,
  }) => TodoRecord(
    id: id,
    title: title ?? this.title,
    completed: completed ?? this.completed,
    going: going ?? this.going,
    position: position ?? this.position,
    createdAt: createdAt,
    updatedAt: updatedAt,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'completed': completed,
    'going': ?going,
    'position': ?position,
    'updated_at': updatedAt.toIso8601String(),
  };
}

/// A failed request, with a message fit for the user.
class TodoException implements Exception {
  const TodoException(this.message, [this.code]);

  factory TodoException.http(int code, String message) =>
      TodoException(switch (code) {
        401 => 'Invalid key. Check TODO_WRITE_KEY in Settings.',
        403 => 'This key cannot write todos. Use TODO_WRITE_KEY.',
        400 => 'Invalid input: $message',
        404 => 'This todo no longer exists.',
        _ => 'HTTP $code: $message',
      }, code);

  static const invalidResponse = TodoException(
    'The server returned an invalid response.',
  );

  final String message;

  /// The HTTP status, or null when there was no usable response.
  final int? code;

  @override
  String toString() => message;
}

/// [text] as a base URL without a trailing slash, or null unless it is a plain
/// HTTPS URL.
Uri? parseServerUrl(String text) {
  final url = Uri.tryParse(text.trim());
  if (url == null ||
      !url.isScheme('https') ||
      url.host.isEmpty ||
      url.userInfo.isNotEmpty ||
      url.hasQuery ||
      url.hasFragment) {
    return null;
  }
  return url.replace(path: url.path.replaceFirst(RegExp(r'/+$'), ''));
}

/// [title] the way the server stores it.
String serverTitle(String title) =>
    title.replaceAll(RegExp(r'\s+'), ' ').replaceAll(RegExp(r'^ | $'), '');

class TodoClient {
  TodoClient(
    this._http,
    this._base,
    this._key, {
    this.timeout = const Duration(seconds: 30),
  });

  final http.Client _http;
  final Uri _base;
  final String _key;
  final Duration timeout;

  Future<Object?> _request(
    String method, {
    String? id,
    Map<String, String>? query,
    Map<String, Object>? body,
  }) async {
    // dart:io quotes an invalid header, and so the key, in its error.
    if (!RegExp(r'^[\x21-\x7e]+$').hasMatch(_key)) {
      throw TodoException.http(401, '');
    }
    final abort = Completer<void>();
    final url = Uri.parse('$_base/api/todos${id == null ? '' : '/$id'}');
    final request =
        http.AbortableRequest(
            method,
            query == null ? url : url.replace(queryParameters: query),
            abortTrigger: abort.future,
          )
          // A redirect could carry the key to another host.
          ..followRedirects = false
          ..headers['Authorization'] = 'Bearer $_key';
    if (body != null) {
      request
        ..headers['Content-Type'] = 'application/json'
        ..bodyBytes = utf8.encode(jsonEncode(body));
    }

    final http.Response response;
    try {
      response = await _http
          .send(request)
          .then(http.Response.fromStream)
          .timeout(timeout);
    } on TimeoutException {
      abort.complete();
      throw const TodoException('The request timed out.');
    } on http.ClientException catch (error) {
      throw TodoException(_safe('Could not connect: ${error.message}'));
    } on IOException {
      throw const TodoException('Could not connect securely to the server.');
    }

    Object? json;
    try {
      json = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      // Judged below: a 204 and many errors have no JSON body.
    }
    final expected = switch (method) {
      'POST' => 201,
      'DELETE' => 204,
      _ => 200,
    };
    if (response.statusCode != expected) {
      final message = switch (json) {
        {'error': final String message} => message,
        _ => 'Please try again.',
      };
      throw TodoException.http(response.statusCode, _safe(message));
    }
    return json;
  }

  String _safe(String message) => message.replaceAll(_key, '[key]');

  static T _decode<T>(Object? json, T Function(Map<String, dynamic>) read) {
    try {
      return read(json as Map<String, dynamic>);
    } catch (_) {
      throw TodoException.invalidResponse;
    }
  }

  /// Every todo. The server's order can change between pages, so a todo can be
  /// missing here and still exist: check with [find].
  Future<List<TodoRecord>> list() async {
    final todos = <String, TodoRecord>{};
    final seen = <int>{};
    int? offset;
    do {
      final json = await _request(
        'GET',
        query: {'limit': '50', if (offset != null) 'offset': '$offset'},
      );
      offset = _decode(json, (page) {
        for (final row in page['todos'] as List) {
          final todo = TodoRecord.fromJson(row as Map<String, dynamic>);
          todos[todo.id] = todo;
        }
        return page['next_offset'] as int?;
      });
      if (offset != null && !seen.add(offset)) {
        throw TodoException.invalidResponse;
      }
    } while (offset != null);
    return todos.values.toList();
  }

  /// The todo, or null when the server says it doesn't exist.
  Future<TodoRecord?> find(String id) async {
    final Object? json;
    try {
      json = await _request('GET', id: id);
    } on TodoException catch (error) {
      if (error.code == 404) return null;
      rethrow;
    }
    return _decode(json, TodoRecord.fromJson);
  }

  Future<TodoRecord> create(String title, {bool? going, int? position}) async =>
      _decode(
        await _request(
          'POST',
          body: {'title': title, 'going': ?going, 'position': ?position},
        ),
        TodoRecord.fromJson,
      );

  Future<TodoRecord> update(
    String id, {
    String? title,
    bool? completed,
    bool? going,
    int? position,
  }) async => _decode(
    await _request(
      'PATCH',
      id: id,
      body: {
        'title': ?title,
        'completed': ?completed,
        'going': ?going,
        'position': ?position,
      },
    ),
    TodoRecord.fromJson,
  );

  Future<void> delete(String id) => _request('DELETE', id: id);
}
