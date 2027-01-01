import 'package:new_bot_mobile/handoff/handoffs.dart';
import 'package:new_bot_mobile/pairing/report_reader.dart';
import 'package:new_bot_mobile/runtime/phone_scope.dart';
import 'package:new_bot_mobile/chat/materials.dart';

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:new_bot_mobile/chat/reading.dart';
import 'package:new_bot_mobile/devices/device.dart';
import 'package:new_bot_mobile/pairing/report.dart';
import 'package:new_bot_mobile/pairing/computer_link.dart';
import 'package:new_bot_mobile/pairing/session.dart';
import 'package:new_bot_mobile/pairing/protocol.dart';
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/theme.dart';
import 'package:new_bot_mobile/ui/dialogs.dart';
import 'package:new_bot_mobile/ui/navigation.dart';

Future<void> openTask(
  BuildContext context,
  ComputerLink link,
  String bot,
  String id, {
  bool reading = false,
  Handoffs? jobs,
}) async {
  final strings = Strings.of(context);
  final grant = link.session?.grant;
  final generation = link.generation;
  bool valid() =>
      generation == link.generation &&
      link.session?.grant == grant &&
      link.can('history') &&
      link.names.containsKey(bot);
  try {
    final rows = (await link.inspect(bot, 'task', id: id)).items;
    if (!context.mounted || !valid()) return;
    if (rows.isEmpty) throw Problem.invalid;
    if (reading) {
      await readReport(context, link, bot, id, rows, valid, jobs: jobs);
      return;
    }
    await page<void>(context, _TaskDetail(link, bot, id, rows, valid, jobs));
  } on Object {
    if (context.mounted) await notice(context, strings.remoteFailure);
  }
}

class _TaskDetail extends StatefulWidget {
  const _TaskDetail(
    this.link,
    this.bot,
    this.id,
    this.initial,
    this.valid,
    this.jobs,
  );
  final Handoffs? jobs;
  final ComputerLink link;
  final String bot, id;
  final List<PanelItem> initial;
  final bool Function() valid;
  @override
  State<_TaskDetail> createState() => _TaskDetailState();
}

class _TaskDetailState extends State<_TaskDetail> {
  late var rows = widget.initial;
  ComputerLink get link => widget.link;
  String get bot => widget.bot;
  String get id => widget.id;
  bool valid() => mounted && widget.valid();
  bool get active =>
      rows.first.kind == 'running' || rows.first.kind == 'waiting';
  Timer? timer;
  bool stale = false;
  @override
  void initState() {
    super.initState();
    if (active) {
      timer = Timer.periodic(const Duration(seconds: 5), (_) => refresh());
    }
  }

  Future<void> refresh() async {
    if (!valid() || link.acting || ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    try {
      final latest = await link.inspect(bot, 'task', id: id);
      if (!valid() || latest.items.isEmpty) return;
      setState(() {
        rows = latest.items;
        stale = false;
      });
      if (!active) timer?.cancel();
    } on Exception {
      if (valid()) setState(() => stale = true);
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context);
    final stopping = rows.any((row) => row.kind == 'stopping');
    final steps = rows.where(
      (row) => const {'tool', 'action', 'say', 'thinking'}.contains(row.kind),
    );
    final executor =
        rows.where((row) => row.kind == 'team').firstOrNull?.id ?? bot;
    final time = rows.where((row) => row.kind == 'time').firstOrNull;
    final last = DateTime.tryParse(time?.title ?? '')?.toUtc();
    final started = int.tryParse(time?.id ?? '');
    final elapsed = last == null || started == null
        ? null
        : Duration(
            milliseconds:
                (active
                    ? DateTime.now().millisecondsSinceEpoch
                    : last.millisecondsSinceEpoch) -
                started,
          );
    String stamp(String value) {
      final instant = DateTime.tryParse(value);
      return instant == null
          ? value
          : instant
                .toUtc()
                .add(const Duration(hours: 8))
                .toString()
                .substring(0, 19);
    }

    final first = rows.first;
    final revision = rows.where((row) => row.kind == 'revision').firstOrNull;

    final text = [
      id,
      if (stale) strings.handoffLast,
      if (stopping && active)
        strings.remoteStopping
      else
        switch (first.kind) {
          'done' => strings.remoteDone,
          'failed' => strings.remoteFailed,
          'waiting' => strings.remoteWaiting,
          'running' => strings.remoteRunning,
          'stopped' => strings.remoteStopped,
          _ => strings.remoteInterrupted,
        },
      for (final row in rows.where((row) => row.kind == 'team')) row.title,
      if (time != null)
        '${strings.lastUpdate} · ${stamp(time.title)}\n${time.body}',
      if (elapsed != null && !elapsed.isNegative)
        '${strings.taskElapsed} · ${elapsed.toString().split('.').first}',
      if (steps.isNotEmpty) strings.taskActivity,
      for (final step in steps)
        '${stamp(step.title)} · ${strings.progressStep(step.id)} · ${step.kind == "thinking" ? strings.taskThinking : step.body}',
      for (final row in rows.where(
        (row) => row.kind == 'received' || row.kind == 'delivered',
      ))
        '${row.kind == 'received' ? strings.receivedChange : strings.sentChange} · ${row.body}',
      first.body,
    ].join('\n\n');
    final navigator = Navigator.of(context);
    return Reader(
      first.title,
      text,
      guard: link,
      valid: valid,
      actions: [
        if (first.kind == 'done' && first.body.trim().isNotEmpty)
          CupertinoButton(
            onPressed: () => readReport(
              context,
              link,
              bot,
              id,
              rows,
              valid,
              jobs: widget.jobs,
            ),
            child: Text(strings.readReport),
          ),
        if (active && !stopping && link.can('stopTask'))
          CupertinoButton(
            onPressed: () async {
              if (!await confirmStop(context) || !valid() || !active) return;
              try {
                if (await link.act({
                  'kind': 'stopTask',
                  'botId': bot,
                  'taskId': id,
                }) is! Accepted) {
                  throw Problem.invalid;
                }
                await refresh();
              } on Exception {
                if (context.mounted) {
                  await notice(context, strings.remoteFailure);
                }
              }
            },
            child: Text(strings.stop),
          ),
        if (active)
          CupertinoButton(onPressed: refresh, child: Text(strings.refreshNow)),
        if (rows.any((row) => row.kind == 'time' && row.body.isNotEmpty) &&
            link.can('materials') &&
            link.can('core'))
          CupertinoButton(
            onPressed: () async {
              try {
                final source = await link.inspect(bot, 'source', id: id);
                if (context.mounted && valid()) {
                  await page<void>(
                    context,
                    Reader(
                      strings.sourceTitle,
                      [
                        source.items.first.body,
                        for (final item in source.items.skip(1))
                          '${strings.searchResults} · ${item.title}\n${item.body}',
                      ].join('\n\n'),
                      guard: link,
                      valid: valid,
                    ),
                  );
                }
              } on Exception {
                if (context.mounted) {
                  await notice(context, strings.remoteFailure);
                }
              }
            },
            child: Text(strings.sourceTitle),
          ),
        if (first.kind == 'done')
          if (PhoneScope.of(context) case final local?)
            CupertinoButton(
              onPressed: () =>
                  quoteOnPhone(context, local, first.body, link, valid),
              child: Text(strings.bringToPhone),
            ),
        if (first.kind == 'done' &&
            link.can('send') &&
            link.session?.recipient != null)
          CupertinoButton(
            onPressed: () => askAbout(context, link, id, executor, valid),
            child: Text(strings.askExecutor),
          ),
        if (rows.any((row) => row.kind == 'weekly') &&
            canReport(link) &&
            link.can('routines') &&
            link.can('materials'))
          CupertinoButton(
            onPressed: () => weekly(context, link, bot, id),
            child: Text(strings.weekly),
          ),
        if (active && !stopping && revision != null && link.can('amend'))
          CupertinoButton(
            onPressed: () async {
              final change = await revise(
                context,
                strings.amend,
                '',
                action: strings.generate,
                guard: link,
                valid: valid,
              );
              if (change == null || change.trim().isEmpty || !valid()) return;
              try {
                if (await link.act({
                  'kind': 'amend',
                  'botId': bot,
                  'taskId': id,
                  'revision': int.parse(revision.id),
                  'change': change,
                }) is! Accepted) {
                  throw Problem.invalid;
                }
                if (context.mounted) navigator.pop();
              } on Object {
                if (context.mounted) {
                  final thread = link.computer?.thread(Bot(bot, ''));
                  if (thread != null && valid()) {
                    link.edit(
                      bot,
                      [
                        if (thread.draft.isNotEmpty) thread.draft,
                        change,
                      ].join('\n'),
                    );
                    thread.load(thread.draft, thread.history);
                  }
                  await notice(
                    context,
                    valid() ? strings.reportStale : strings.remoteFailure,
                  );
                }
              }
            },
            child: Text(strings.amend),
          ),
        if (!active && link.can('send'))
          CupertinoButton(
            onPressed: () async {
              final input = await revise(
                context,
                strings.askAgain,
                '#$id\n> ${first.body}\n',
                action: strings.useDraft,
                guard: link,
                valid: valid,
              );
              if (input == null || !valid()) return;
              final thread = link.computer!.thread(Bot(bot, ''));
              link.edit(
                bot,
                [if (thread.draft.isNotEmpty) thread.draft, input].join('\n'),
              );
              thread.load(thread.draft, thread.history);
              if (context.mounted) navigator.pop();
            },
            child: Text(strings.askAgain),
          ),
      ],
    );
  }
}

Future<bool> confirmStop(BuildContext context) async {
  final strings = Strings.of(context);
  return await showCupertinoDialog<bool>(
        context: context,
        builder: (context) => CupertinoAlertDialog(
          title: Text(strings.stopConfirm),
          actions: [
            CupertinoDialogAction(
              onPressed: () => Navigator.pop(context, false),
              child: Text(strings.cancel),
            ),
            CupertinoDialogAction(
              isDestructiveAction: true,
              onPressed: () => Navigator.pop(context, true),
              child: Text(strings.stop),
            ),
          ],
        ),
      ) ??
      false;
}

String progressLabel(Strings strings, Progress task) {
  final active = task.status == 'waiting' || task.status == 'running';
  return task.stopping && active
      ? strings.remoteStopping
      : switch (task.status) {
          'waiting' => strings.remoteWaiting,
          'running' => strings.remoteRunning,
          'done' => strings.remoteDone,
          'failed' => strings.remoteFailed,
          'stopped' => strings.remoteStopped,
          _ => strings.remoteInterrupted,
        };
}

class TaskProgress extends StatelessWidget {
  const TaskProgress({super.key, required this.task, this.onOpen, this.onStop});
  final Progress task;
  final VoidCallback? onStop, onOpen;
  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context);
    final active = task.status == 'waiting' || task.status == 'running';
    final status = progressLabel(strings, task);
    return Container(
      decoration: BoxDecoration(
        color: Palette.surface.resolveFrom(context),
        borderRadius: cardRadius,
      ),
      padding: const EdgeInsets.all(12),
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: onOpen,
            child: Text(task.title, style: Font.name),
          ),
          if (onOpen != null)
            CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: onOpen,
              child: Text(strings.readFull, style: Font.preview),
            ),
          Row(
            children: [
              Expanded(
                child: Text(
                  [
                    status,
                    if (task.step > 0) strings.progressStep(task.step),
                  ].join(' · '),
                  style: Font.preview,
                ),
              ),
              if (active && !task.stopping && onStop != null)
                CupertinoButton(onPressed: onStop, child: Text(strings.stop)),
            ],
          ),
          if (task.result case final text?) Reading(text),
        ],
      ),
    );
  }
}
