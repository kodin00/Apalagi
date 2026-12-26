import 'dart:async';
import 'dart:io';

import 'package:apalagi/data/todo_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fakes.dart';

void main() {
  final base = Uri.parse('https://todo.test');

  Matcher fails(String message) => throwsA(
    isA<TodoException>().having((e) => e.message, 'message', message),
  );

  TodoClient answering(int status, String body) => TodoClient(
    MockClient((_) async => http.Response(body, status)),
    base,
    writeKey,
  );

  test('explains failures like the Swift app', () async {
    const body = '{"error":"Nope"}';
    final messages = {
      400: 'Invalid input: Nope',
      401: 'Invalid key. Check TODO_WRITE_KEY in Settings.',
      403: 'This key cannot write todos. Use TODO_WRITE_KEY.',
      404: 'This todo no longer exists.',
      500: 'HTTP 500: Nope',
    };
    for (final MapEntry(key: status, value: message) in messages.entries) {
      await expectLater(answering(status, body).list(), fails(message));
    }
    await expectLater(
      answering(502, '<html>').list(),
      fails('HTTP 502: Please try again.'),
    );
    for (final junk in ['<html>', '[]', '{"todos":[{"id":"../x"}]}']) {
      await expectLater(
        answering(200, junk).list(),
        fails('The server returned an invalid response.'),
      );
    }
  });

  test('reads every page', () async {
    final server = FakeServer();
    for (var i = 0; i < 120; i++) {
      server.add('Todo $i');
    }
    final client = TodoClient(server.client, base, writeKey);
    expect(await client.list(), hasLength(120));
    expect(server.count('GET'), 3);
  });

  test('stops when the paging loops', () async {
    await expectLater(
      answering(200, '{"todos":[],"next_offset":50}').list(),
      fails('The server returned an invalid response.'),
    );
  });

  test('gives up after the timeout', () async {
    final client = TodoClient(
      MockClient((_) => Completer<http.Response>().future),
      base,
      writeKey,
      timeout: const Duration(milliseconds: 20),
    );
    await expectLater(client.list(), fails('The request timed out.'));
  });

  test('never puts the key in a message', () async {
    await expectLater(
      answering(500, '{"error":"Bad $writeKey"}').list(),
      fails('HTTP 500: Bad [key]'),
    );
    // Real client: dart:io would quote this header in its error.
    final client = TodoClient(http.Client(), base, 'line\nbreak');
    await expectLater(
      client.list(),
      fails('Invalid key. Check TODO_WRITE_KEY in Settings.'),
    );
  });

  test('does not follow redirects with the key', () async {
    var leaked = false;
    final other = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    other.listen((request) {
      leaked = true;
      request.response.close();
    });
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen(
      (request) => request.response.redirect(
        Uri.parse('http://127.0.0.1:${other.port}/api/todos'),
      ),
    );
    addTearDown(() => other.close(force: true));
    addTearDown(() => server.close(force: true));
    final httpClient = http.Client();
    addTearDown(httpClient.close);

    final client = TodoClient(
      httpClient,
      Uri.parse('http://127.0.0.1:${server.port}'),
      writeKey,
    );
    await expectLater(client.list(), fails('HTTP 302: Please try again.'));
    expect(leaked, isFalse);
  });

  test('accepts only plain HTTPS base URLs', () {
    expect('${parseServerUrl(' https://A.test/ ')}', 'https://a.test');
    expect('${parseServerUrl('https://a.test/x//')}', 'https://a.test/x');
    for (final bad in [
      '',
      'a.test',
      'http://a.test',
      'https://',
      'https://me:pw@a.test',
      'https://a.test?x=1',
      'https://a.test#x',
    ]) {
      expect(parseServerUrl(bad), isNull, reason: bad);
    }
  });

  test('normalizes titles like the server', () {
    expect(serverTitle('\u00a0 a \t\n b\u2028c \ufeff'), 'a b c');
  });
}
