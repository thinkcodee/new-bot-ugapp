import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:new_bot_mobile/runtime/ask_user.dart';

enum Api {
  chat('Chat Completions', '/chat/completions'),
  responses('Responses', '/responses'),
  messages('Messages', '/messages');

  const Api(this.label, this.path);
  final String label, path;
}

String endpoint(String base, Api api) {
  final uri = Uri.parse(base);
  if (uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      RegExp(r'[\s\\\x00-\x1f]').hasMatch(base) ||
      base.length > 1000) {
    throw const FormatException();
  }
  final address = base.replaceFirst(RegExp(r'/+$'), '');
  if (Api.values.any((a) => a != api && address.endsWith(a.path))) {
    throw const FormatException();
  }
  return address.endsWith(api.path) ? address : '$address${api.path}';
}

final class _ToolsUnavailable implements Exception {}

final class Online {
  Online(this.address, this.model, this.key, [this.api = Api.chat]);
  final String address, model, key;
  final Api api;
  static const vault = FlutterSecureStorage();
  static Future<Online> load(String id, String recipient) async {
    final raw = await vault.read(key: 'provider.$id');
    if (raw == null) throw const FormatException();
    if (jsonDecode(raw) case [String address, String model, String key]) {
      final provider = Online(address, model, key);
      if (provider.recipient == recipient) return provider;
    }
    throw const FormatException();
  }

  String get recipient => '$model · $address';
  HttpClient? _client;
  bool _cancelled = false;

  void cancel() {
    _cancelled = true;
    _client?.close(force: true);
  }

  Map<String, Object> payload(
    String prompt,
    String? image, {
    bool questions = false,
  }) {
    final data = <String, Object>{'model': model, 'stream': true};
    if (questions) {
      data['tools'] = [
        switch (api) {
          Api.chat => const {'type': 'function', 'function': AskUser.function},
          Api.responses => const {
            'type': 'function',
            ...AskUser.function,
            'strict': false,
          },
          Api.messages => const {
            'name': AskUser.name,
            'description': AskUser.description,
            'input_schema': AskUser.schema,
          },
        },
      ];
    }
    if (api == Api.responses) {
      return {
        ...data,
        'store': false,
        'input': [
          {
            'role': 'user',
            'content': [
              {'type': 'input_text', 'text': prompt},
              if (image != null) {'type': 'input_image', 'image_url': image},
            ],
          },
        ],
      };
    }
    Object picture(String url) {
      if (api == Api.chat) {
        return {
          'type': 'image_url',
          'image_url': {'url': url},
        };
      }
      final value = UriData.parse(url);
      if (!value.isBase64 ||
          !['image/jpeg', 'image/png'].contains(value.mimeType)) {
        throw const FormatException();
      }
      return {
        'type': 'image',
        'source': {
          'type': 'base64',
          'media_type': value.mimeType,
          'data': value.contentText,
        },
      };
    }

    return {
      ...data,
      if (api == Api.chat) 'stream_options': {'include_usage': true},
      if (api == Api.messages) 'max_tokens': 4096,
      'messages': [
        {
          'role': 'user',
          'content': image == null
              ? prompt
              : [
                  {'type': 'text', 'text': prompt},
                  picture(image),
                ],
        },
      ],
    };
  }

  Future<HttpClientResponse> _request(
    String url,
    Map<String, Object>? body,
  ) async {
    final uri = Uri.parse(url);
    if (_cancelled ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        key.trim().isEmpty ||
        key.contains(RegExp(r'[\r\n]'))) {
      throw const FormatException();
    }
    final client = _client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    final request = await client
        .openUrl(body == null ? 'GET' : 'POST', uri)
        .timeout(const Duration(seconds: 20));
    request.followRedirects = false;
    if (api == Api.messages) {
      request.headers.set('x-api-key', key);
      request.headers.set('anthropic-version', '2023-06-01');
    } else {
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $key');
    }
    if (body != null) {
      request.headers.contentType = ContentType.json;
      request.add(utf8.encode(jsonEncode(body)));
    }
    final response = await request.close().timeout(const Duration(seconds: 60));
    if (body?['tools'] != null &&
        (response.statusCode == 400 || response.statusCode == 422)) {
      final reason = (await _read(response).join()).toLowerCase();
      if ((reason.contains('tools') || reason.contains('function calling')) &&
          (reason.contains('not support') ||
              reason.contains('unsupported') ||
              reason.contains('unknown parameter') ||
              reason.contains('extra inputs are not permitted'))) {
        throw _ToolsUnavailable();
      }
    }
    if (response.statusCode != 200) throw const FormatException();
    return response;
  }

  static Stream<String> _read(Stream<List<int>> source) {
    var bytes = 0;
    return source
        .timeout(const Duration(seconds: 60))
        .map((chunk) {
          bytes += chunk.length;
          if (bytes > 4000000) throw const FormatException();
          return chunk;
        })
        .transform(utf8.decoder);
  }

  Future<Object?> _json(String url, [Map<String, Object>? data]) async {
    try {
      final body = await _read(await _request(url, data)).join();
      return jsonDecode(body);
    } finally {
      _close();
    }
  }

  Future<List<String>> models() async {
    if (!address.endsWith(api.path)) throw const FormatException();
    final result = await _json(
      '${address.substring(0, address.length - api.path.length)}/models',
    );
    if (result case {'data': List<Object?> entries}) {
      final ids = {
        for (final row in entries)
          if (row case {'id': String id}
              when id.trim().isNotEmpty &&
                  id.length <= 200 &&
                  !id.contains(key))
            id.trim(),
      }.take(2000).toList();
      if (ids.isNotEmpty) return ids;
    }
    throw const FormatException();
  }

  Future<String> search(String query) async {
    if (address != 'https://api.deepseek.com/chat/completions' ||
        api != Api.chat ||
        query.trim().isEmpty ||
        query.length > 200) {
      throw const FormatException();
    }
    final result = await _json('https://api.deepseek.com/v1/tools/search', {
      'query': query,
      'count': 8,
    });
    if (result case {'results': List<Object?> hits}) {
      final lines = <String>[];
      for (final hit in hits.take(8)) {
        if (hit case {'title': String title, 'url': String url}) {
          final text = hit['summary'] == ''
              ? hit['snippet']
              : hit['summary'] ?? hit['snippet'];
          final uri = Uri.tryParse(url);
          if (uri == null ||
              !['https', 'http'].contains(uri.scheme) ||
              uri.host.isEmpty ||
              title.length > 500 ||
              url.length > 2048) {
            continue;
          }
          lines.add(
            [
              title,
              url,
              if (text is String)
                text.length > 800 ? text.substring(0, 800) : text,
            ].join('\n'),
          );
        }
      }
      final body = lines.join('\n\n');
      if (!body.contains(key)) return body;
    }
    throw const FormatException();
  }

  void _close() {
    _client?.close(force: true);
    _client = null;
  }

  Future<void> test() async {
    final result = await reply('Reply OK.').last;
    if (result.trim().isEmpty) throw const FormatException();
  }

  Stream<String> reply(
    String prompt, {
    String? image,
    void Function(int)? usage,
    AskUser? ask,
  }) async* {
    if (model.trim().isEmpty) throw const FormatException();
    try {
      late final HttpClientResponse response;
      try {
        response = await _request(
          address,
          payload(prompt, image, questions: ask != null),
        );
      } on _ToolsUnavailable {
        _close();
        ask = null;
        response = await _request(address, payload(prompt, image));
      }
      yield* decode(response, usage, api, ask);
    } finally {
      _close();
    }
  }

  static Stream<String> decode(
    Stream<List<int>> source,
    void Function(int)? usage, [
    Api api = Api.chat,
    AskUser? ask,
  ]) async* {
    var text = '';
    var input = 0;
    var output = 0;
    await for (final line in _read(source).transform(const LineSplitter())) {
      if (!line.startsWith('data:')) continue;
      final data = line.substring(5).trim();
      if (data == '[DONE]' && api == Api.chat) return;
      final Object? part = jsonDecode(data);
      if (part case {'error': Object()}) throw const FormatException();
      switch (api) {
        case Api.chat:
          ask?.chat(part);
          if (part case {'usage': {'total_tokens': int count}}) {
            usage?.call(count);
          }
          if (part case {
            'choices': [
              {
                'finish_reason':
                    'length' ||
                    'content_filter' ||
                    'aborted' ||
                    'insufficient_system_resource',
              },
              ...,
            ],
          }) {
            throw const FormatException();
          }
          if (part case {
            'choices': [{'delta': {'content': String delta}}, ...],
          }) {
            text += delta;
            yield text;
          }
        case Api.responses:
          switch (part) {
            case {'type': 'response.output_text.delta', 'delta': String delta}:
              text += delta;
              yield text;
            case {'type': 'response.completed', 'response': final response}:
              ask?.responses(response);
              if (response case {'usage': {'total_tokens': int count}}) {
                usage?.call(count);
              }
              return;
            case {
              'type': 'error' || 'response.failed' || 'response.incomplete',
            }:
              throw const FormatException();
          }
        case Api.messages:
          ask?.messages(part);
          switch (part) {
            case {
              'type': 'message_start',
              'message': {'usage': {'input_tokens': int count}},
            }:
              input = count;
            case {
              'type': 'content_block_delta',
              'delta': {'type': 'text_delta', 'text': String delta},
            }:
              text += delta;
              yield text;
            case {
              'type': 'message_delta',
              'delta': {'stop_reason': 'max_tokens' || 'refusal'},
            }:
              throw const FormatException();
            case {
              'type': 'message_delta',
              'usage': {'output_tokens': int count},
            }:
              output = count;
            case {'type': 'message_stop'}:
              usage?.call(input + output);
              return;
            case {'type': 'error'}:
              throw const FormatException();
          }
      }
      if (text.length > 500000) throw const FormatException();
    }
    throw const FormatException();
  }
}
