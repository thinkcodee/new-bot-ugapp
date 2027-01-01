import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:new_bot_mobile/runtime/online.dart';

import 'test_service.dart';

void main() {
  final client = TestClient();
  const key = 'test-only-secret';
  setUp(() => client.requests.clear());
  for (final api in Api.values) {
    test(
      '${api.label} lists models and sends only one short test',
      () => HttpOverrides.runZoned(() async {
        final model = Online(
          endpoint('https://example.test/v1', api),
          'bot',
          key,
          api,
        );
        client.response = TestResponse(
          200,
          '{"data":[{"id":"bot"},{"id":"bot"},{"id":"$key"}]}',
        );
        expect(await model.models(), ['bot']);
        final get = client.requests.single;
        expect(get.method, 'GET');
        expect(get.uri.toString(), 'https://example.test/v1/models');
        expect(get.body, isEmpty);
        final lines = switch (api) {
          Api.chat => ['{"choices":[{"delta":{"content":"OK"}}]}', '[DONE]'],
          Api.messages => [
            '{"type":"content_block_delta","delta":{"type":"text_delta","text":"OK"}}',
            '{"type":"message_stop"}',
          ],
          Api.responses => [
            '{"type":"response.output_text.delta","delta":"OK"}',
            '{"type":"response.completed","response":{}}',
          ],
        };
        client.response = TestResponse(
          200,
          lines.map((line) => 'data: $line\n\n').join(),
        );
        await model.test();
        expect(client.requests.length, 2);
        final post = client.requests.last;
        expect(post.uri.toString(), model.address);
        expect(post.followRedirects, false);
        expect(post.method, 'POST');
        final headers = post.headers.values;
        expect(headers['x-api-key'], api == Api.messages ? key : null);
        expect(
          headers['authorization'],
          api == Api.messages ? null : 'Bearer $key',
        );
        expect(post.body, contains('Reply OK.'));
        expect(post.body, isNot(contains(key)));
        expect(post.body, isNot(contains('tools')));
        final data = jsonDecode(post.body) as Map<String, Object?>;
        expect(data['model'], 'bot');
        expect(data['stream'], true);
        expect(data[api == Api.responses ? 'input' : 'messages'], hasLength(1));
      }, createHttpClient: (_) => client),
    );
  }
  test(
    'No redirects, retries or fallbacks on a failed test',
    () => HttpOverrides.runZoned(() async {
      client.response = TestResponse(307, '');
      final model = Online(
        'https://example.test/v1/chat/completions',
        'a',
        key,
      );
      await expectLater(model.test(), throwsFormatException);
      expect(client.requests.single.followRedirects, false);
      model.cancel();
      await expectLater(model.test(), throwsFormatException);
      expect(client.requests, hasLength(1));
    }, createHttpClient: (_) => client),
  );
  test(
    'Search is restricted to the official DeepSeek endpoint and explicit query',
    () => HttpOverrides.runZoned(() async {
      client.response = TestResponse(
        200,
        '{"results":[{"title":"Title","url":"https://example.com","summary":"Hit"},{"title":"Bad","url":"file:///local"}]}',
      );
      final other = Online(
        'https://example.test/v1/chat/completions',
        'a',
        key,
      );
      await expectLater(other.search('data'), throwsFormatException);
      final model = Online(
        'https://api.deepseek.com/chat/completions',
        'a',
        key,
      );
      expect(await model.search('keyword'), 'Title\nhttps://example.com\nHit');
      expect(jsonDecode(client.requests.single.body), {
        'query': 'keyword',
        'count': 8,
      });
      expect(client.requests.single.uri.path, '/v1/tools/search');
    }, createHttpClient: (_) => client),
  );
}
