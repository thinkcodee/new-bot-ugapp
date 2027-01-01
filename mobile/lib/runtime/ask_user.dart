import 'dart:convert';

typedef QuestionDraft = ({String text, List<String> answers});

final class AskUser {
  static const name = 'ask_user';
  static const description =
      'Show a tappable choice in the chat title and wait for the user. '
      'Call this once when asked to offer choices or when a decision is needed. '
      'Use the user’s language. Put the recommended answer first. '
      'Do not repeat the question or choices as plain text.';
  static const schema = {
    'type': 'object',
    'properties': {
      'question': {'type': 'string', 'maxLength': 120},
      'answers': {
        'type': 'array',
        'items': {'type': 'string', 'maxLength': 24},
        'minItems': 2,
        'maxItems': 4,
      },
    },
    'required': ['question', 'answers'],
    'additionalProperties': false,
  };
  static const function = {
    'name': name,
    'description': description,
    'parameters': schema,
  };

  final _arguments = StringBuffer();
  bool _started = false;
  bool _finished = false;
  int? _block;
  void _start(Object? tool) {
    if (_started || tool != name) throw const FormatException();
    _started = true;
  }

  void _append(Object? chunk) {
    if (!_started ||
        _finished ||
        chunk is! String ||
        _arguments.length + chunk.length > 8192) {
      throw const FormatException();
    }
    _arguments.write(chunk);
  }

  void chat(Object? part) {
    if (part case {
      'choices': [{'delta': {'tool_calls': List<Object?> calls}}, ...],
    }) {
      for (final call in calls) {
        if (call case {'index': 0, 'function': Map<String, dynamic> function}) {
          if (function['name'] case final tool?) _start(tool);
          if (function['arguments'] case final chunk?) _append(chunk);
        } else {
          throw const FormatException();
        }
      }
    }
    if (part case {'choices': [{'finish_reason': 'tool_calls'}, ...]}) {
      _finished = true;
    }
  }

  void responses(Object? response) {
    if (response case {'output': List<Object?> items}) {
      for (final item in items) {
        if (item case {
          'type': 'function_call',
          'name': final tool,
          'arguments': final arguments,
        }) {
          _start(tool);
          _append(arguments);
          _finished = true;
        }
      }
    }
  }

  void messages(Object? part) {
    switch (part) {
      case {
        'type': 'content_block_start',
        'index': int index,
        'content_block': {'type': 'tool_use', 'name': final tool},
      }:
        _start(tool);
        _block = index;
      case {
        'type': 'content_block_delta',
        'index': int index,
        'delta': {'type': 'input_json_delta', 'partial_json': final chunk},
      }:
        if (index != _block) throw const FormatException();
        _append(chunk);
      case {'type': 'content_block_stop', 'index': int index}
          when index == _block:
        _finished = true;
    }
  }

  QuestionDraft? get result {
    if (!_started && !_finished) return null;
    if (!_started || !_finished) throw const FormatException();
    return parse(jsonDecode(_arguments.toString()));
  }

  static QuestionDraft parse(Object? input) {
    String line(Object? value, int max) {
      if (value is String &&
          value.isNotEmpty &&
          value.length <= max * 2 &&
          value.runes.length <= max &&
          value.trim().isNotEmpty &&
          !RegExp(r'[\x00-\x1f\x7f\u2028\u2029]').hasMatch(value)) {
        return value.trim();
      }
      throw const FormatException();
    }

    if (input case {'question': final text, 'answers': List<Object?> list}
        when list.length >= 2 && list.length <= 4) {
      final answers = list.map((value) => line(value, 24)).toSet();
      if (answers.length == list.length) {
        return (
          text: line(text, 120),
          answers: List<String>.unmodifiable(answers),
        );
      }
    }
    throw const FormatException();
  }
}
