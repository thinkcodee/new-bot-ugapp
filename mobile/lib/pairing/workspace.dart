import 'package:new_bot_mobile/pairing/message_context.dart';
import 'package:new_bot_mobile/runtime/phone_scope.dart';
import 'package:new_bot_mobile/chat/materials.dart';
import 'package:new_bot_mobile/pairing/task_detail.dart';

import 'dart:convert';

import 'package:new_bot_mobile/pairing/report.dart';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:new_bot_mobile/chat/chrome.dart';
import 'package:new_bot_mobile/chat/reading.dart';
import 'package:new_bot_mobile/devices/device.dart';

import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/pairing/computer_link.dart';
import 'package:new_bot_mobile/pairing/protocol.dart';
import 'package:new_bot_mobile/theme.dart';
import 'package:new_bot_mobile/ui/beijing_time.dart';
import 'package:new_bot_mobile/ui/dialogs.dart';
import 'package:new_bot_mobile/ui/navigation.dart';

typedef Citation = void Function(int seq, String text);

class Workspace extends StatefulWidget {
  const Workspace(
    this.link,
    this.bot,
    this.tab, {
    super.key,
    this.cite,
    this.initial = "",
  });
  final String initial;
  final ComputerLink link;
  final Bot bot;
  final int tab;
  final Citation? cite;
  @override
  State<Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<Workspace> {
  ComputerLink get link => widget.link;
  String get id => widget.bot.id;
  late final grant = link.session?.grant;
  late final generation = link.generation;
  final items = <PanelItem>[];
  int? next;
  bool failed = false, busy = true;
  late String query = widget.initial;
  late final search = TextEditingController(text: query);
  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  bool get valid =>
      mounted &&
      generation == link.generation &&
      grant == link.session?.grant &&
      (widget.tab != 3 || link.can('history')) &&
      link.session?.threads.containsKey(id) == true;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (valid) load();
    });
  }

  Future<void> load({bool more = false}) async {
    setState(() {
      busy = true;
      failed = false;
      if (!more) {
        items.clear();
        next = null;
      }
    });
    try {
      final sections = switch (widget.tab) {
        0 => [
          if (link.can('history')) 'tasks',
          if (link.can('routines')) 'routines',
        ],
        1 => ['core'],
        2 => ['materials'],
        3 => ['history'],
        _ => ['questions'],
      };
      for (final section in sections) {
        if (!valid ||
            !link.can(
              section == 'tasks' || section == 'questions'
                  ? 'history'
                  : section,
            )) {
          continue;
        }
        final data = await link.inspect(
          id,
          section,
          before: next,
          query: query.isEmpty ? null : query,
        );
        if (!valid) return;
        items.addAll(data.items);
        next = data.next;
      }
    } on Exception {
      failed = true;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> compare(PanelItem current) async {
    final strings = Strings.of(context);
    try {
      final pageData = await link.inspect(id, 'versions', id: current.id);
      if (!mounted || !valid) return;
      if (pageData.items.isEmpty) {
        return await notice(context, strings.noEarlierVersion);
      }
      final previous = pageData.items.single;
      final oldLines = previous.body.split('\n'),
          newLines = current.body.split('\n');
      var start = 0, oldEnd = oldLines.length, newEnd = newLines.length;
      while (start < oldEnd &&
          start < newEnd &&
          oldLines[start] == newLines[start]) {
        start++;
      }
      while (start < oldEnd &&
          start < newEnd &&
          oldLines[oldEnd - 1] == newLines[newEnd - 1]) {
        oldEnd--;
        newEnd--;
      }
      final delta = [
        _stamp(previous.title),
        strings.versionComparison,
        '',
        for (final line in oldLines.getRange(start, oldEnd)) '− $line',
        for (final line in newLines.getRange(start, newEnd)) '+ $line',
      ].join('\n');
      await page<void>(
        context,
        Reader(
          current.title,
          delta,
          plain: true,
          guard: link,
          valid: () => valid,
        ),
      );
    } on Object {
      if (mounted) await notice(context, strings.remoteFailure);
    }
  }

  Future<void> open(PanelItem row) async {
    final strings = Strings.of(context);
    try {
      final kind = row.kind;
      if (kind == 'paused' || kind == 'enabled') {
        final enable = kind == 'paused';
        if (!await confirm(
              context,
              enable ? strings.resumeRoutine : strings.pauseRoutine,
              [
                row.title,
                row.body,
                if (enable) strings.routineWarning,
              ].join('\n'),
              guard: link,
              valid: () => valid,
            ) ||
            !valid) {
          return;
        }
        if (await link.act({
          'kind': 'toggle',
          'botId': id,
          'id': row.id,
          'enabled': enable,
        }) is! Accepted) {
          throw Problem.invalid;
        }
        if (valid) await load();
        return;
      }
      if (kind == 'ignored') {
        if (!link.can('decide')) return;
        if (!await confirm(
              context,
              strings.restore,
              title(row),
              guard: link,
              valid: () => valid,
            ) ||
            !valid) {
          return;
        }
        if (await link.act({
          'kind': 'restore',
          'botId': id,
          'seq': int.parse(row.id),
          'at': int.parse(row.title),
        }) is! Accepted) {
          throw Problem.invalid;
        }
        if (valid) await load();
        return;
      }
      if (kind == 'question') {
        final data = jsonDecode(row.body);
        if (data case {
          'question': String text,
          'answers': List<dynamic> answers,
        }) {
          if (!link.can('decide') || !link.can('send')) {
            return await notice(context, text);
          }
          final desktop = link.can('execute');
          bool current() => valid && desktop == link.can('execute');
          final answer = await choose(
            context,
            [...answers.cast<String>(), strings.draft, strings.ignore],
            title: desktop ? '$text\n${strings.remoteExecution}' : text,
            guard: link,
            valid: current,
          );
          if (!mounted || !current() || answer == null) return;
          final seq = int.parse(row.id), at = int.parse(row.title);
          if (answer == strings.ignore) {
            await link.act({
              'kind': 'ignore',
              'seq': seq,
              'at': at,
              'botId': id,
            });
          } else {
            final free = answer == strings.draft;
            final input = free
                ? await revise(
                    context,
                    text,
                    '',
                    help: desktop ? strings.remoteExecution : null,
                    action: strings.generate,
                    guard: link,
                    valid: current,
                  )
                : answer;
            if (input == null || !current()) return;
            await link.send(
              id,
              question: (
                seq: seq,
                at: at,
                text: text,
                answers: answers.cast<String>(),
              ),
              answer: input,
              free: free,
            );
          }
          if (valid) await load();
        }
        return;
      }
      if (widget.tab == 0) {
        await openTask(context, link, id, row.id);
        if (valid) await load();
        return;
      }
      final detail = kind == 'file' || kind == 'app' || widget.tab == 3
          ? (await link.inspect(
              id,
              widget.tab == 3 ? 'message' : kind,
              id: row.id,
            )).items.single
          : row;
      if (!valid || !mounted) return;
      final navigator = Navigator.of(context);
      await page<void>(
        context,
        Reader(
          title(row),
          detail.body,
          plain: kind == 'app',
          guard: link,
          valid: () => valid,
          actions: [
            if (widget.tab == 3) ...[
              CupertinoButton(
                onPressed: () =>
                    showConversation(context, link, id, detail, () => valid),
                child: Text(strings.contextTitle),
              ),
              CupertinoButton(
                onPressed: () {
                  navigator.pop();
                  if (widget.cite != null) {
                    navigator.pop();
                  } else {
                    query = '';
                    search.clear();
                    load();
                  }
                },
                child: Text(strings.contextLatest),
              ),
            ],
            if (kind == 'file' || kind == 'app' || widget.tab == 3)
              if (PhoneScope.of(context) case final local?)
                CupertinoButton(
                  onPressed: () => quoteOnPhone(
                    context,
                    local,
                    detail.body,
                    link,
                    () => valid,
                  ),
                  child: Text(strings.bringToPhone),
                ),
            if (kind == 'file')
              CupertinoButton(
                onPressed: () => compare(detail),
                child: Text(strings.seeChanges),
              ),
            if (widget.cite != null && link.can('send'))
              CupertinoButton(
                onPressed: () {
                  widget.cite!(int.parse(row.id), detail.body);
                  navigator.pop();
                  navigator.pop();
                },
                child: Text(strings.quote),
              ),
            if ((kind == 'flow' || kind == 'file') && canReport(link))
              CupertinoButton(
                onPressed: () =>
                    report(context, link, widget.bot, selected: detail),
                child: Text(strings.report),
              ),
          ],
        ),
      );
    } on Object {
      if (mounted) await notice(context, strings.remoteFailure);
    }
  }

  String title(PanelItem row) {
    final strings = Strings.of(context);
    return switch (row.kind) {
      'duty' => strings.duty,
      'flow' => '${strings.flows} · ${row.title}',
      'app' => '${strings.miniApps} · ${row.title}',
      'skill' => '${strings.skills} · ${row.title}',
      'enabled' || 'paused' =>
        '${strings.routines} · ${row.title} · ${row.kind == 'paused' ? strings.resumeRoutine : strings.pauseRoutine}',
      'question' || 'ignored' =>
        (jsonDecode(row.body) as Map<String, dynamic>)['question'] as String,
      'bot' => markdownPreview(row.body),
      'user' => row.body,
      _ => row.title,
    };
  }

  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context);
    if (!valid) return Text(strings.offline);
    return Column(
      children: [
        if (widget.tab == 3)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: CupertinoSearchTextField(
              controller: search,
              placeholder: strings.searchChat,
              onSubmitted: (value) {
                if (busy) return;
                query = value.trim();
                load();
              },
            ),
          ),
        if (widget.tab == 0 && canReport(link))
          RowEntry(
            strings.report,
            icon: CupertinoIcons.doc_text,
            open: () => report(context, link, widget.bot),
          ),
        if (widget.tab == 0 && link.can('history'))
          RowEntry(
            strings.waitingForYou,
            open: () => openHistory(context, link, widget.bot, questions: true),
          ),
        for (final row in items)
          RowEntry(
            title(row),
            subtitle: switch (row.kind) {
              'question' => null,
              'ignored' =>
                link.can('decide') ? strings.restore : strings.ignore,
              'user' || 'bot' => '#${row.id} · ${_stamp(row.title)}',
              'running' => strings.remoteRunning,
              'waiting' => strings.remoteWaiting,
              'failed' => strings.remoteFailed,
              'done' => strings.remoteDone,
              'stopped' => strings.remoteStopped,
              'interrupted' => strings.remoteInterrupted,
              _ => row.body,
            },
            open: () => open(row),
          ),
        if (busy)
          const CupertinoActivityIndicator()
        else if (failed)
          CupertinoButton(onPressed: load, child: Text(strings.tryAgain))
        else if (next != null)
          CupertinoButton(
            onPressed: () => load(more: true),
            child: Text(strings.loadEarlier),
          )
        else if (items.isEmpty)
          Text(
            link.can(
                  [
                    'history',
                    'core',
                    'materials',
                    'history',
                    'history',
                  ][widget.tab],
                )
                ? strings.noItems
                : strings.panelAccess,
            style: Font.preview,
          ),
      ],
    );
  }
}

String _stamp(String raw) => beijingTimeFromMilliseconds(int.parse(raw));

Future<void> openHistory(
  BuildContext context,
  ComputerLink link,
  Bot bot, {
  bool questions = false,
  String initial = "",
  Citation? cite,
}) async {
  final strings = Strings.of(context);
  await page<void>(
    context,
    CupertinoPageScaffold(
      navigationBar: CupertinoNavigationBar(
        middle: Text(questions ? strings.waitingForYou : strings.history),
      ),
      child: SafeArea(
        child: ListenableBuilder(
          listenable: link,
          builder: (context, child) => ListView(
            padding: const EdgeInsets.all(14),
            children: [
              Workspace(
                link,
                bot,
                questions ? 4 : 3,
                cite: cite,
                initial: initial,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
