import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pahlevani/data/datasources/training_session/training_session_local_datasource.dart';

/// downloadFile when the connection breaks mid-transfer (Android cuts a
/// backgrounded app's network: "Connection closed while receiving data").
/// Real sockets, not mocks: the first request gets half the body and a
/// closed socket; later requests are answered as the test case says.
void main() {
  final payload = List<int>.generate(64 * 1024, (i) => i % 251);
  final half = payload.length ~/ 2;
  late ServerSocket server;
  late Directory dir;
  late List<String> requests; // raw request heads, in order

  /// Starts a server: request 1 drops after [half] bytes; request n > 1 is
  /// answered by [later] with the request head.
  Future<void> serve(void Function(Socket, String) later) async {
    requests = [];
    server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((socket) async {
      final head = utf8.decode(await socket.first);
      requests.add(head);
      if (requests.length == 1) {
        socket.add(utf8.encode('HTTP/1.1 200 OK\r\n'
            'Content-Length: ${payload.length}\r\n\r\n'));
        socket.add(payload.sublist(0, half));
      } else {
        later(socket, head);
      }
      await socket.flush();
      await socket.close();
    });
  }

  void answerRange(Socket socket, String head) {
    final start = int.parse(
        RegExp(r'[Rr]ange: bytes=(\d+)-').firstMatch(head)!.group(1)!);
    final rest = payload.sublist(start);
    socket.add(utf8.encode('HTTP/1.1 206 Partial Content\r\n'
        'Content-Range: bytes $start-${payload.length - 1}/${payload.length}\r\n'
        'Content-Length: ${rest.length}\r\n\r\n'));
    socket.add(rest);
  }

  void answerFull(Socket socket, String _) {
    socket.add(utf8.encode('HTTP/1.1 200 OK\r\n'
        'Content-Length: ${payload.length}\r\n\r\n'));
    socket.add(payload);
  }

  TrainingSessionLocalDataSourceImpl dataSource(
          {Future<void> Function()? waitUntilForeground}) =>
      TrainingSessionLocalDataSourceImpl(
        dio: Dio(),
        retryPolicy: const DownloadRetryPolicy(
            maxAttempts: 3, baseDelay: Duration(milliseconds: 10)),
        waitUntilForeground: waitUntilForeground,
      );

  String url() => 'http://127.0.0.1:${server.port}/a.mp3';

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('pahlevani_resume_');
  });

  tearDown(() async {
    await server.close();
    if (dir.existsSync()) await dir.delete(recursive: true);
  });

  test('a dropped connection is retried and resumes where it stopped',
      () async {
    await serve(answerRange);
    final target = '${dir.path}/a.mp3';
    final progress = <int>[];

    await dataSource().downloadFile(url(), target, (r, t) {
      expect(t, payload.length, reason: 'total stays the whole file');
      progress.add(r);
    });

    expect(File(target).readAsBytesSync(), payload);
    expect(requests, hasLength(2));
    expect(requests[1], contains('bytes=$half-'),
        reason: 'the second request asks only for the missing part');
    expect(progress.last, payload.length);
  });

  test(
      'a server that ignores the range gets a clean restart, not a doubled '
      'file', () async {
    await serve(answerFull);
    final target = '${dir.path}/a.mp3';

    await dataSource().downloadFile(url(), target, (_, __) {});

    expect(File(target).readAsBytesSync(), payload);
  });

  test('a retry waits until the app is back in the foreground', () async {
    await serve(answerRange);
    final target = '${dir.path}/a.mp3';
    final foreground = Completer<void>();

    final done = dataSource(waitUntilForeground: () => foreground.future)
        .downloadFile(url(), target, (_, __) {});
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(requests, hasLength(1), reason: 'no retry while in background');

    foreground.complete();
    await done;
    expect(File(target).readAsBytesSync(), payload);
  });

  test('a manual retry after giving up resumes from the kept part', () async {
    await serve((socket, head) {
      // Every later request drops too — until the test lets it through.
      socket.add(utf8.encode('HTTP/1.1 503 Service Unavailable\r\n'
          'Content-Length: 0\r\n\r\n'));
    });
    final target = '${dir.path}/a.mp3';
    await expectLater(dataSource().downloadFile(url(), target, (_, __) {}),
        throwsA(anything));
    expect(File(target).existsSync(), isFalse);
    await server.close();

    await serve(answerRange);
    // Fresh server: its request 1 drops again, so make it the range answer.
    requests.add('(first request already used)');
    await dataSource().downloadFile(url(), target, (_, __) {});

    expect(File(target).readAsBytesSync(), payload);
    expect(requests[1], contains('bytes=$half-'));
  });
}
