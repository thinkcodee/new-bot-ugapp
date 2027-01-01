import 'package:new_bot_mobile/handoff/handoff_page.dart';
import 'package:new_bot_mobile/handoff/handoffs.dart';

import 'dart:convert';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:new_bot_mobile/chat/reading.dart';
import 'package:new_bot_mobile/chat/section_reader.dart';
import 'package:new_bot_mobile/devices/bot_avatar.dart';
import 'package:new_bot_mobile/devices/device_menu.dart';
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/pairing/computer_link.dart';
import 'package:new_bot_mobile/pairing/protocol.dart';
import 'package:new_bot_mobile/pairing/task_detail.dart';
import 'package:new_bot_mobile/runtime/phone_scope.dart';
import 'package:new_bot_mobile/settings/sections.dart';
import 'package:new_bot_mobile/ui/dialogs.dart';
import 'package:new_bot_mobile/ui/navigation.dart';

List<(String, String)> reportParts(String body, String title) {
  final heading = RegExp(r'^#{1,4}\s+(.+)$');
  final pieces = <(String, String)>[];
  final paragraph = StringBuffer();
  String label = title;
  bool code = false;
  void flush() {
    if (paragraph.isNotEmpty) {
      pieces.add((label, paragraph.toString()));
      paragraph.clear();
    }
  }

  for (final line in const LineSplitter().convert(body)) {
    final match = heading.firstMatch(line);
    if (!code && pieces.length < 23) {
      if (match != null) {
        flush();
        label = match[1]!;
      } else if (paragraph.length > 1600 && line.trim().isEmpty) {
        flush();
        label = '$title ${pieces.length + 1}';
      }
    }
    if (line.startsWith('~~~') || line.startsWith('```')) code = !code;
    paragraph.writeln(line);
  }
  flush();
  return pieces;
}

typedef Checkpoint = ({String bot, String task, int section});
String _key(ComputerLink link) =>
    'read/${link.computer?.id}/${link.session?.grant}/report-position';
Checkpoint? position(ComputerLink link) {
  if (!link.can('read') || !link.can('history')) return null;
  final source = link.store?.option(_key(link));
  if (source == null || source.isEmpty) return null;
  try {
    if (jsonDecode(source) case [String bot, String task, int section]
        when link.names.containsKey(bot) && section >= 0) {
      return (bot: bot, task: task, section: section);
    }
  } on FormatException {
    return null;
  }
  return null;
}

class ResumeReport extends StatelessWidget {
  const ResumeReport(this.links, {super.key, this.jobs});
  final Handoffs? jobs;
  final List<ComputerLink> links;
  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge(links),
      builder: (context, _) {
        final rows = <Widget>[];
        for (final link in links) {
          final saved = position(link);
          if (saved == null) continue;
          final thread = link.session?.threads[saved.bot];
          final title = thread?.tasks
              .where((row) => row.id == saved.task)
              .firstOrNull
              ?.title;
          rows.add(
            Entry(
              title ?? s.continueReading,
              icon: CupertinoIcons.doc_text,
              subtitle:
                  '${link.computer?.label(s)} · ${link.bot(saved.bot).label(s)} · ${s.continueReading} ${saved.section + 1}',
              open: () => openTask(
                context,
                link,
                saved.bot,
                saved.task,
                reading: true,
                jobs: jobs,
              ),
            ),
          );
        }
        return rows.isEmpty ? const SizedBox.shrink() : Section(rows);
      },
    );
  }
}

Future<void> readReport(
  BuildContext context,
  ComputerLink link,
  String bot,
  String id,
  List<PanelItem> rows,
  bool Function() valid, {
  Handoffs? jobs,
}) async {
  final s = Strings.of(context);
  final local = PhoneScope.of(context);
  final first = rows.first;
  final sections = reportParts(first.body, s.findings);
  if (first.kind != 'done' || sections.isEmpty || !valid()) {
    return notice(context, s.contextMissing);
  }
  final saved = position(link);
  final initial = saved?.task == id && saved?.bot == bot
      ? saved!.section.clamp(0, sections.length - 1)
      : 0;
  void save(int section) {
    if (valid()) local?.change(_key(link), jsonEncode([bot, id, section]));
  }

  local?.store.markGuide('report');
  save(initial);
  final executor =
      rows.where((item) => item.kind == 'team').firstOrNull?.id ?? bot;
  final source = '${link.computer?.label(s)} · ${link.bot(bot).label(s)}';
  await page<void>(
    context,
    ListenableBuilder(
      listenable: link,
      builder: (context, _) {
        if (!valid()) {
          return DetailPage(s.readReport, [Caption(s.alertExpired)]);
        }
        final canSend =
            link.can('send') &&
            link.names.containsKey(executor) &&
            link.session?.recipient != null;
        final transfer = jobs != null && jobs.targets.isNotEmpty;
        Future<void> follow() async {
          final choice = transfer
              ? await choose(
                  context,
                  [if (canSend) s.askExecutor, s.handoff],
                  guard: link,
                  valid: valid,
                )
              : s.askExecutor;
          if (!context.mounted || !valid()) return;
          if (choice == s.askExecutor && canSend) {
            await askAbout(context, link, id, executor, valid);
          } else if (choice == s.handoff && jobs != null) {
            openHandoff(
              context,
              jobs,
              'chief',
              '${s.followUpReport} · ${first.title}\n\n${first.body}',
              sourceValid: valid,
            );
          }
        }

        return SectionReader(
          title: first.title,
          subtitle: '$source\n${s.positionSaved}',
          initial: initial,
          onRead: save,
          sections: [
            for (final (label, body) in sections) (label, Reading(body)),
          ],
          follow: canSend || transfer ? follow : null,
        );
      },
    ),
  );
}

Future<void> askAbout(
  BuildContext context,
  ComputerLink link,
  String id,
  String executor,
  bool Function() valid,
) async {
  final s = Strings.of(context);
  final recipient = link.session?.recipient;
  final desktop = link.can('execute');
  bool allowed() =>
      valid() &&
      link.can('send') &&
      link.session?.recipient == recipient &&
      link.can('execute') == desktop;
  final message = await revise(
    context,
    s.askExecutor,
    '',
    help: '${s.askHelp}\n${desktop ? s.remoteExecution : recipient}\n#$id',
    action: s.generate,
    guard: link,
    valid: allowed,
  );
  if (message == null || message.trim().isEmpty || !allowed()) return;
  try {
    await link.send(executor, taskQuote: id, answer: '#$id\n$message');
    if (context.mounted) Navigator.pop(context);
  } on Exception {
    if (context.mounted) await notice(context, s.remoteFailure);
  }
}
