import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new_bot_mobile/runtime/accounts.dart';
import 'package:new_bot_mobile/runtime/phone_runtime.dart';
import 'package:new_bot_mobile/runtime/online.dart';

// Exercise the same request writer, status handling, and stream reader used by
// the phone. No real key, TLS connection, or external service is involved.
class _Headers implements HttpHeaders {
  final values = <String, Object>{};
  @override
  ContentType? contentType;
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) =>
      values[name] = value;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class TestResponse extends Stream<List<int>> implements HttpClientResponse {
  TestResponse(this.statusCode, String body)
    : source = (() => Stream.value(body));
  TestResponse.stream(this.source) : statusCode = 200;
  @override
  final int statusCode;
  @override
  int get contentLength => -1;
  final Stream<String> Function() source;
  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => source()
      .map(utf8.encode)
      .listen(
        onData,
        onError: onError,
        onDone: onDone,
        cancelOnError: cancelOnError,
      );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Request implements HttpClientRequest {
  _Request(this.method, this.uri, this.response);
  @override
  final String method;
  @override
  final Uri uri;
  final TestResponse response;
  @override
  final _Headers headers = _Headers();
  @override
  bool followRedirects = true;
  String body = '';
  @override
  void add(List<int> data) => body += utf8.decode(data);
  @override
  Future<HttpClientResponse> close() async => response;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class TestClient implements HttpClient {
  final requests = <_Request>[];
  late TestResponse response;
  @override
  Duration? connectionTimeout;
  @override
  String? userAgent = 'Test';
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    final request = _Request(method, url, response);
    requests.add(request);
    return request;
  }

  @override
  void close({bool force = false}) {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Service extends HttpOverrides {
  final client = TestClient();
  @override
  HttpClient createHttpClient(SecurityContext? context) => client;
}

TestClient installTestClient() {
  final previous = HttpOverrides.current;
  final service = _Service();
  HttpOverrides.global = service;
  addTearDown(() => HttpOverrides.global = previous);
  return service.client;
}

Future<TestClient> connectService(
  PhoneRuntime local, {
  String reply = 'OK',
  Stream<String> Function()? stream,
}) async {
  final client = installTestClient();
  FlutterSecureStorage.setMockInitialValues({});
  client.response = TestResponse.stream(() async* {
    await for (final chunk in stream?.call() ?? Stream.value(reply)) {
      final event = jsonEncode({
        'choices': [
          {
            'delta': {'content': chunk},
          },
        ],
      });
      yield 'data: $event\n\n';
    }
    yield 'data: [DONE]\n\n';
  });
  await local.models.add(
    Service.custom,
    'Test',
    'https://example.test',
    Api.chat,
    'test-credential',
    ['test-model', 'other'],
    'test-model',
    main: true,
  );
  return client;
}
