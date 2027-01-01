import 'dart:async';
import 'dart:convert';

import 'package:new_bot_mobile/runtime/ask_user.dart';
import 'package:new_bot_mobile/runtime/android_updates.dart';
import 'package:new_bot_mobile/runtime/clean_image.dart';
import 'package:new_bot_mobile/runtime/organization.dart';
import 'package:new_bot_mobile/runtime/online.dart';
import 'package:new_bot_mobile/runtime/accounts.dart';

import 'package:flutter/foundation.dart';
import 'package:new_bot_mobile/devices/device.dart';
import 'package:new_bot_mobile/storage/phone_store.dart';

enum LocalFailure { image, cloud, noModel, storage, tooLong, interrupted }

final class PhoneRuntime extends ChangeNotifier {
  PhoneRuntime(this.store) {
    purgeExpired();
    for (final profile in store.bots) {
      final questions = store.questions(profile.id);
      phone.thread(Bot(profile.id, profile.name))
        ..questions = questions.isNotEmpty && _restoreBy(profile.id) != null
            ? const []
            : questions
        ..load(profile.draft, store.history(profile.id, limit: 60));
    }
  }
  final PhoneStore store;
  late final updates = defaultTargetPlatform == TargetPlatform.android
      ? AndroidUpdates(store)
      : null;
  late final organization = Organization(store, notifyListeners);
  final Device phone = Device.phone();
  DateTime? _restoreBy(String id) {
    final stamp = int.tryParse(store.option('restoreBy/$id') ?? '');
    return stamp == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(stamp, isUtc: true);
  }

  List<({Bot bot, DateTime until})> get recoverable => [
    for (final profile in store.bots)
      if (_restoreBy(profile.id) case final until?
          when until.isAfter(DateTime.now()))
        (bot: Bot(profile.id, profile.name), until: until),
  ];
  bool dismiss(String id) {
    if (id == 'chief' ||
        active == id ||
        hasIndividualService(id) ||
        _restoreBy(id) != null ||
        store.handoffs.hasPending(id)) {
      return false;
    }
    store.setOption(
      'restoreBy/$id',
      DateTime.now()
          .add(const Duration(days: 7))
          .millisecondsSinceEpoch
          .toString(),
    );
    phone.thread(Bot(id, '')).questions = const [];
    notifyListeners();
    return true;
  }

  bool deleteBot(String id) {
    if (id == 'chief' ||
        active == id ||
        _restoreBy(id) == null ||
        hasIndividualService(id) ||
        store.handoffs.hasPending(id)) {
      return false;
    }
    models.select(
      id,
      null,
      save: (config) {
        store.eraseDismissed(id, config);
        phone.forgetThread(id);
        if (failureBot == id) {
          failureBot = null;
          failure = null;
        }
      },
    );
    return true;
  }

  void purgeExpired() {
    for (final id in store.expiredBots(DateTime.now())) {
      try {
        deleteBot(id);
      } on Exception {
        // A failed transaction leaves the timestamp in place for the next open.
      }
    }
  }

  void restore(String id) {
    if (recoverable.any((item) => item.bot.id == id)) {
      phone.thread(Bot(id, '')).questions = store.questions(id);
      change('restoreBy/$id', '');
    }
  }

  List<Bot> get bots => store.bots
      .where((profile) => _restoreBy(profile.id) == null)
      .map(
        (row) => Bot(
          row.id,
          row.name,
          int.tryParse(store.option('style/${row.id}') ?? '') ?? 0,
          store.option('avatar/${row.id}'),
          store.level(row.id),
          int.tryParse(store.option('color/${row.id}') ?? ''),
        ),
      )
      .toList();
  late bool useBotColor = store.option('bubble') == 'bot';
  bool shortTask = false;
  bool _answering = false;
  String? active;
  String? failureBot;
  LocalFailure? failure;
  String partial = '';
  String sending = '';
  bool savedInputAsNote = false;
  StreamIterator<String>? _generation;
  Online? _online;
  (String, String)? _destination;
  (String, String)? _route(String id) {
    final direct = models.legacy(id);
    if (direct != null) return (id, direct);
    final current = models.choice(id) ?? models.main;
    return current.configured ? (current.account, current.model) : null;
  }

  late final ModelBook models = ModelBook(store, () {
    if (active case final id? when _route(id) != _destination) {
      stop();
    }
    if (failureBot case final id?
        when failure == LocalFailure.noModel && ready(id)) {
      failure = null;
    }
    notifyListeners();
  });
  String? recipient(String id) => models.recipient(id);
  bool hasIndividualService(String id) =>
      models.legacy(id) != null || models.choice(id)?.configured == true;
  bool ready(String id) => _route(id) != null;

  void language(String? language) {
    store.language = language;
    notifyListeners();
  }

  void change(String key, String value) {
    store.setOption(key, value);
    if (key == 'bubble') useBotColor = value == 'bot';
    notifyListeners();
  }

  void refresh(String id, {bool earlier = false, Set<int> removed = const {}}) {
    final thread = phone.thread(Bot(id, ''));
    if (removed.isNotEmpty) thread.questions = store.questions(id);
    final remaining = removed.isEmpty
        ? thread.history
        : thread.history
              .where((row) => !removed.contains(row.sequence))
              .toList();
    final limit = earlier || remaining.isEmpty
        ? 60
        : removed.isNotEmpty && remaining.length < 60
        ? 60 - remaining.length
        : 0;
    final previous = limit == 0
        ? const <Message>[]
        : store.history(
            id,
            before: remaining.firstOrNull?.sequence,
            limit: limit,
          );
    thread.load(
      thread.draft,
      previous.isEmpty ? remaining : [...previous, ...remaining],
    );
    notifyListeners();
  }

  void saveBot(
    String? id,
    String name,
    String duty,
    String memory, {
    String? address,
    int? style,
    String? group,
    int? color,
    bool clearPhoto = false,
    ({Choice? choice})? model,
  }) {
    final botId = id ?? DateTime.now().microsecondsSinceEpoch.toString();
    void save(String? encoded) => store.saveBot(
      id: botId,
      name: name,
      duty: duty,
      memory: memory,
      options: {
        'models': ?encoded,
        if (botId == 'chief') 'address': ?address,
        if (style != null) 'style/$botId': '$style',
        'group/$botId': ?group,
        if (color != null) 'color/$botId': '$color',
        if (clearPhoto) 'avatar/$botId': '',
      },
    );
    if (model != null) {
      models.select(botId, model.choice, save: save);
    } else {
      save(null);
      notifyListeners();
    }
  }

  void edit(String id, String text) {
    final thread = phone.thread(Bot(id, ''));
    thread.draft = text;
    try {
      store.draft(id, text);
      if (failureBot == id && failure != null) {
        failure = null;
        notifyListeners();
      }
    } on Exception {
      _failed(id, LocalFailure.storage);
    }
  }

  void _failed(String id, LocalFailure issue) {
    failureBot = id;
    failure = issue;
    notifyListeners();
  }

  void ignoreQuestion(Bot bot, Question item, {required bool restore}) {
    if (active != null || _restoreBy(bot.id) != null) {
      throw const FormatException();
    }
    store.ignoreQuestion(bot.id, item, restore: restore);
    phone.thread(bot).questions = store.questions(bot.id);
    notifyListeners();
  }

  Future<void> send(
    String id, {
    bool task = false,
    ({Question question, String text})? answer,
  }) async {
    if (active != null || _restoreBy(id) != null) return;
    final thread = phone.thread(Bot(id, ''));
    final input = answer?.text ?? thread.draft;
    final pending = thread.questions;
    if (answer != null && (task || !pending.any(answer.question.matches))) {
      return;
    }
    final matches = pending
        .where((q) => q.answers.contains(input.trim()))
        .toList();
    final resolved =
        answer?.question ??
        (!task && matches.length == 1 ? matches.single : null);
    final ask = !task && (pending.length < maxQuestions || resolved != null)
        ? AskUser()
        : null;
    if (input.trim().isEmpty) return;
    final destination = _route(id);
    if (destination == null) return _failed(id, LocalFailure.noModel);
    final sentAt = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final image = answer == null ? store.option('image/$id') : null;
    final bot = store.bots.singleWhere((row) => row.id == id);
    final history = store.history(id, limit: 60);
    String encode() => jsonEncode({
      'task': task
          ? 'Complete the short writing task. Return only the result.'
          : 'Reply to the latest message.',
      if (resolved != null) 'replyTo': resolved.text,
      'name': bot.name,
      if (id == 'chief' && (store.option('address') ?? '').isNotEmpty)
        'addressUserAs': store.option('address'),
      'duty': bot.duty,
      'memory': bot.memory,
      if (store.option('summary/$id') case final note? when note.isNotEmpty)
        'summary': note,
      'history': history
          .map(
            (message) => {message.isUser ? 'user' : 'assistant': message.text},
          )
          .toList(),
      'message': input,
    });
    var prompt = encode();
    while (prompt.length > 12000 && history.isNotEmpty) {
      history.removeRange(0, history.length >= 2 ? 2 : 1);
      prompt = encode();
    }
    if (prompt.length > 12000) return _failed(id, LocalFailure.tooLong);
    savedInputAsNote = false;
    sending = input;
    _answering = answer != null;
    if (!_answering) thread.draft = '';
    shortTask = task;
    _destination = destination;
    active = id;
    failure = null;
    partial = '';
    notifyListeners();
    if (active != id || !ready(id)) return;
    late final StreamIterator<String> generation;
    late final String model;
    Stream<String> online() async* {
      String? picture;
      if (image != null && image.isNotEmpty) {
        try {
          picture = await cleanImage(image);
        } on Object {
          throw LocalFailure.image;
        }
        if (_generation != generation) return;
      }
      final provider = await models.provider(id);
      if (active != id ||
          _route(id) != destination ||
          _generation != generation) {
        return;
      }
      model = provider.model;
      _online = provider;
      yield* provider.reply(
        prompt,
        image: picture,
        ask: ask,
        usage: (count) => store.setOption(
          'tokens/$id',
          '${count + (int.tryParse(store.option("tokens/$id") ?? "") ?? 0)}',
        ),
      );
    }

    generation = StreamIterator(online());
    _generation = generation;
    try {
      while (await generation.moveNext()) {
        if (_generation != generation || !ready(id)) return;
        partial = generation.current;
        notifyListeners();
      }
      if (_generation != generation || !ready(id)) return;
      final question = ask?.result;
      if (question != null && !partial.contains(question.text)) {
        partial = [
          if (partial.trim().isNotEmpty) partial.trimRight(),
          question.text,
        ].join('\n\n');
      }
      if (partial.trim().isEmpty) throw LocalFailure.cloud;
      try {
        store.finish(
          id,
          input,
          partial,
          nextDraft: thread.draft,
          question: question,
          resolved: resolved,
          preserveDraft: _answering,
          task: task,
          sentAt: sentAt,
          model: model,
        );
        if (image != null && store.option('image/$id') == image) {
          store.setOption('image/$id', '');
        }
        if (question != null || resolved != null) {
          thread.questions = store.questions(id);
        }
        thread.load(thread.draft, [
          ...thread.history,
          ...store.history(id, limit: 2),
        ]);
      } on Exception {
        throw LocalFailure.storage;
      }
    } on Object catch (error) {
      if (_generation == generation) {
        _recover(id, error is LocalFailure ? error : LocalFailure.cloud);
      }
    } finally {
      if (_generation == generation) {
        _generation = null;
        _online = null;
        active = null;
        sending = '';
        partial = '';
        notifyListeners();
      }
    }
  }

  void _recover(String id, LocalFailure issue) {
    final thread = phone.thread(Bot(id, ''));
    try {
      if (!_answering && thread.draft.isEmpty) {
        thread.draft = sending;
        store.draft(id, sending);
      } else if (!_answering && thread.draft != sending) {
        store.keep(id, sending);
        savedInputAsNote = true;
      }
      if (partial.trim().isNotEmpty) {
        store.keep(id, partial, kind: 'unfinished');
      }
    } on Exception {
      issue = LocalFailure.storage;
    }
    partial = '';
    _failed(id, issue);
  }

  void stop() {
    final id = active;
    if (id == null) return;
    _online?.cancel();
    _online = null;
    unawaited(_generation?.cancel());
    _generation = null;
    active = null;
    _recover(id, LocalFailure.interrupted);
    sending = '';
  }

  @override
  void dispose() {
    updates?.dispose();
    _online?.cancel();
    _online = null;
    unawaited(_generation?.cancel());
    _generation = null;
    phone.dispose();
    super.dispose();
  }
}
