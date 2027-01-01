import 'package:new_bot_mobile/devices/device.dart';
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/pairing/computer_link.dart';
import 'package:new_bot_mobile/pairing/protocol.dart';
import 'package:new_bot_mobile/pairing/session.dart';
import 'package:new_bot_mobile/runtime/phone_runtime.dart';

sealed class DecisionSource {
  Object get identity;
  List<Question> get questions;
  bool get available;
  bool get canAnswer;
  bool get canIgnore;
  bool get canWrite;
  bool get canRestore;
  bool get busy;
  bool get replying;
  String failure(Strings strings);
  String hint(Strings strings);
  Future<void> respond(
    Question question,
    String? text, {
    required bool free,
    required bool restore,
  });

  ComputerLink? get link => null;
  Iterable<Progress> get tasks => const [];
  bool get connecting => false;
}

final class PhoneDecisions extends DecisionSource {
  PhoneDecisions(this.local, this.bot);
  final PhoneRuntime local;
  final Bot bot;

  @override
  Object get identity => (local, bot.id, local.recipient(bot.id));
  @override
  List<Question> get questions => local.phone.thread(bot).questions;
  @override
  bool get available => true;
  @override
  bool get canAnswer => local.ready(bot.id);
  @override
  bool get canWrite => canAnswer;
  @override
  bool get canIgnore => true;
  @override
  bool get canRestore => true;
  @override
  bool get busy => local.active != null;
  @override
  bool get replying => busy;
  @override
  String hint(Strings strings) =>
      canAnswer ? strings.localBusy : strings.chooseBeforeSending;
  @override
  String failure(Strings strings) => local.failure == LocalFailure.storage
      ? strings.localError
      : strings.cloudError;

  @override
  Future<void> respond(
    Question question,
    String? text, {
    required bool free,
    required bool restore,
  }) async {
    if (text == null) {
      local.ignoreQuestion(bot, question, restore: restore);
      return;
    }
    if (!free && !question.answers.contains(text)) {
      throw const FormatException();
    }
    await local.send(bot.id, answer: (question: question, text: text));
    if (questions.any(question.matches)) throw const FormatException();
  }
}

final class ComputerDecisions extends DecisionSource {
  ComputerDecisions(this.link, this.id);
  @override
  final ComputerLink link;
  final String id;
  SharedThread? get _thread =>
      link.can('read') ? link.session?.threads[id] : null;
  @override
  Object get identity => (
    link,
    id,
    link.generation,
    link.session?.grant,
    link.session?.recipient,
    link.can('execute'),
  );
  @override
  List<Question> get questions => _thread?.questions ?? const [];
  @override
  bool get available => _thread != null;
  @override
  bool get canAnswer =>
      canIgnore && link.can('send') && link.session?.recipient != null;
  @override
  bool get canWrite => canAnswer && link.can('history');
  @override
  bool get canIgnore => link.can('decide');
  @override
  bool get canRestore => canIgnore && link.can('history');
  @override
  bool get busy => link.acting;
  @override
  bool get replying => _thread?.reply != null;
  @override
  String hint(Strings strings) =>
      canAnswer ? strings.busy : strings.decisionReadOnly;
  @override
  String failure(Strings strings) => strings.remoteFailure;
  @override
  bool get connecting =>
      link.problem == null && link.computer?.isOnline != true;
  @override
  Iterable<Progress> get tasks => (_thread?.tasks ?? const <Progress>[]).where(
    (item) => item.status == 'waiting' || item.status == 'running',
  );

  @override
  Future<void> respond(
    Question question,
    String? text, {
    required bool free,
    required bool restore,
  }) async {
    if (text != null) {
      await link.send(id, question: question, answer: text, free: free);
    } else if (await link.act({
      'botId': id,
      'kind': restore ? 'restore' : 'ignore',
      'seq': question.seq,
      'at': question.at,
    }) is! Accepted) {
      throw Problem.invalid;
    }
  }
}
