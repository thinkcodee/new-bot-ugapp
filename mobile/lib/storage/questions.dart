part of 'phone_store.dart';

extension LocalQuestions on PhoneStore {
  List<Question> questions(String bot) {
    final value = option('questions/$bot');
    if (value == null) return const [];
    final list = jsonDecode(value);
    if (list is! List<Object?> || list.length > maxQuestions) {
      throw const FormatException();
    }
    return [
      for (final row in list)
        if (row case {'seq': int seq, 'at': int at} when seq > 0 && at > 0)
          _item(seq, at, AskUser.parse(row))
        else
          throw const FormatException(),
    ];
  }

  Question _item(int seq, int at, QuestionDraft draft) =>
      (seq: seq, at: at, text: draft.text, answers: draft.answers);

  void _saveQuestions(String bot, List<Question> items) {
    if (items.length > maxQuestions) throw const FormatException();
    if (items.isEmpty) {
      _database.execute('DELETE FROM options WHERE key=?', ['questions/$bot']);
      return;
    }
    setOption(
      'questions/$bot',
      jsonEncode([
        for (final item in items)
          {
            'seq': item.seq,
            'at': item.at,
            'question': item.text,
            'answers': item.answers,
          },
      ]),
    );
  }

  void _finishQuestion(String bot, Question? resolved, QuestionDraft? next) {
    final seq = _database.lastInsertRowId;
    final pending = questions(bot);
    if (resolved != null && !pending.any(resolved.matches)) {
      throw const FormatException();
    }
    _saveQuestions(bot, [
      for (final item in pending)
        if (resolved == null || !resolved.matches(item)) item,
      if (next != null) _item(seq, DateTime.now().millisecondsSinceEpoch, next),
    ]);
  }

  void ignoreQuestion(String bot, Question item, {required bool restore}) {
    final pending = questions(bot);
    if (restore) {
      final exists = _database.select(
        'SELECT 1 FROM messages WHERE bot=? AND seq=? AND sender=0',
        [bot, item.seq],
      ).isNotEmpty;
      if (!exists || pending.any((q) => q.seq == item.seq)) {
        throw const FormatException();
      }
      _saveQuestions(
        bot,
        [...pending, item]..sort((a, b) => a.seq.compareTo(b.seq)),
      );
    } else {
      if (!pending.any(item.matches)) throw const FormatException();
      _saveQuestions(bot, [
        for (final row in pending)
          if (!item.matches(row)) row,
      ]);
    }
  }
}
