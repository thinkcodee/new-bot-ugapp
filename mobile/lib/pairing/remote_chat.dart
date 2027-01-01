import 'package:new_bot_mobile/chat/materials.dart';
import 'package:new_bot_mobile/pairing/task_detail.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:new_bot_mobile/chat/draft_field.dart';
import 'package:new_bot_mobile/devices/device.dart';
import 'package:new_bot_mobile/pairing/decision_island.dart';
import 'package:new_bot_mobile/pairing/decision_source.dart';
import 'package:new_bot_mobile/chat/panel.dart';
import 'package:new_bot_mobile/chat/reading.dart';
import 'package:new_bot_mobile/pairing/workspace.dart';
import 'package:new_bot_mobile/pairing/report.dart';
import 'package:new_bot_mobile/pairing/unconfirmed_message.dart';
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/pairing/computer_link.dart';
import 'package:new_bot_mobile/pairing/connect_page.dart';
import 'package:new_bot_mobile/pairing/protocol.dart';
import 'package:new_bot_mobile/theme.dart';
import 'package:new_bot_mobile/ui/dialogs.dart';
import 'package:new_bot_mobile/ui/navigation.dart';

class RemoteChat extends StatefulWidget {
  const RemoteChat({
    super.key,
    required this.link,
    required this.bot,
    required this.device,
    required this.devices,
    this.showQuestions = false,
  });
  final ComputerLink link;
  final bool showQuestions;
  final Device device;
  final Bot bot;
  final List<Device> devices;
  @override
  State<RemoteChat> createState() => _RemoteChatState();
}

class _RemoteChatState extends State<RemoteChat> {
  ComputerLink get link => widget.link;
  String get id => widget.bot.id;
  final scroll = ScrollController(keepScrollOffset: false);
  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  Future<void> _send({int? quote, bool historical = false}) {
    if (scroll.hasClients) scroll.jumpTo(0);
    return link.send(id, quote: quote, historical: historical);
  }

  Message? quote;
  int? citationGeneration;
  String? failure;
  bool historical = false;
  void _cite(int seq, String text) => setState(() {
    historical = true;
    citationGeneration = link.generation;
    quote = (
      id: '$seq',
      sequence: seq,
      text: text,
      isUser: false,
      at: null,
      model: null,
    );
  });
  Future<void> _more() async {
    final strings = Strings.of(context);
    final choice = await choose(
      context,
      [
        if (can('history')) strings.searchChat,
        if (canReport(link)) strings.report,
        if (canReport(link) && link.can('team') && link.names.length > 1)
          strings.team,
        strings.panel,
      ],
      title: can('execute')
          ? strings.execution
          : can('send')
          ? link.session?.recipient
          : null,
    );
    if (!mounted || choice == null || !link.names.containsKey(id)) return;
    if (choice == strings.team) {
      final names = {
        for (final row in link.names.entries)
          if (row.key != id)
            '@${row.value} · ${row.key}': Bot(row.key, row.value),
      };
      final bot = names[await choose(context, names.keys)];
      if (!mounted || bot == null) return;
      return report(context, link, bot, origin: id);
    }
    if (choice == strings.report) return report(context, link, widget.bot);
    if (choice == strings.searchChat) {
      return openHistory(context, link, widget.bot, cite: _cite);
    }
    showPanel(context, widget.bot, widget.device, link: link);
  }

  bool can(String permission) =>
      (permission != 'send' || link.session?.recipient != null) &&
      link.session?.permissions.contains(permission) == true;

  Future<void> _perform(Future<void> Function() operation) async {
    if (link.acting) return;
    try {
      await operation();
      if (mounted) {
        setState(() {
          failure = null;
          quote = null;
        });
      }
    } on Exception catch (error) {
      if (!mounted) return;
      final strings = Strings.of(context);
      setState(
        () => failure = error is MessageChanged
            ? strings.remoteChanged
            : strings.remoteFailure,
      );
    }
  }

  Future<void> _act(Map<String, Object> action) async {
    if (await link.act({'botId': id, ...action}) is! Accepted) {
      throw Problem.invalid;
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context);
    final thread = widget.device.thread(widget.bot);
    return ListenableBuilder(
      listenable: link,
      builder: (context, child) {
        final data = link.session?.threads[id];
        final desktop = can('execute');
        final generation = link.generation;
        bool current() =>
            generation == link.generation &&
            desktop == can('execute') &&
            can('send');
        final citation = citationGeneration == link.generation ? quote : null;
        final messages = data?.messages ?? const <Message>[];
        final selected =
            citation != null &&
                data != null &&
                (historical && can("history") || messages.contains(citation))
            ? citation
            : null;
        return CupertinoPageScaffold(
          child: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) => DecisionIsland(
                key: ValueKey((link, id)),
                source: ComputerDecisions(link, id),
                bot: data == null ? Bot(id, strings.remoteBots) : link.bot(id),
                device: widget.device,
                devices: widget.devices,
                initiallyOpen: widget.showQuestions,
                panel: data == null
                    ? null
                    : () => showPanel(
                        context,
                        widget.bot,
                        widget.device,
                        link: link,
                      ),
                children: [
                  Expanded(
                    child: data == null
                        ? Center(
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                              ),
                              child: ConnectionStatus(link),
                            ),
                          )
                        : ListView(
                            controller: scroll,
                            reverse: true,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 8,
                            ),
                            children: [
                              for (final item in link.unconfirmed(id))
                                UnconfirmedMessage(
                                  text: item.text,
                                  link: link,
                                  valid: current,
                                  discard: () => link.discardMessage(
                                    item.key,
                                    item.operation,
                                  ),
                                ),
                              for (final item
                                  in link.outgoing(id).toList().reversed)
                                Column(
                                  key: ObjectKey(item),
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Bubble(
                                      item.text,
                                      mine: true,
                                      bot: widget.bot,
                                    ),
                                    Text(
                                      item.accepted
                                          ? strings.remoteAccepted
                                          : strings.remoteSending,
                                      style: Font.detail.copyWith(
                                        color: Palette.soft.resolveFrom(
                                          context,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              if (data.reply case final reply?) ...[
                                if (can('stopReply'))
                                  CupertinoButton(
                                    onPressed: () => _stop({
                                      'kind': 'stopReply',
                                      'runId': reply.id,
                                    }),
                                    child: Text(strings.stop),
                                  ),
                                if (reply.text.isEmpty)
                                  Text(strings.localBusy, style: Font.preview)
                                else
                                  Bubble(reply.text, mine: false),
                              ],

                              for (final message in messages.reversed)
                                Bubble(
                                  message.text,
                                  key: ValueKey(message.id),
                                  mine: message.isUser,
                                  bot: widget.bot,
                                  onHold: () async {
                                    final snapshot = link.generation;
                                    final result = await choose(context, [
                                      strings.shareText,
                                      strings.copyText,
                                      if (can('send')) strings.quote,
                                      strings.readFull,
                                    ]);
                                    if (!mounted ||
                                        !link.names.containsKey(id) ||
                                        snapshot != link.generation ||
                                        result == null) {
                                      return;
                                    }
                                    if (result == strings.shareText) {
                                      await share(this.context, message.text);
                                      return;
                                    }
                                    if (result == strings.copyText) {
                                      copyText(message.text);
                                      return;
                                    }
                                    if (result == strings.quote) {
                                      setState(() {
                                        citationGeneration = snapshot;
                                        quote = message;
                                        historical = false;
                                      });
                                      return;
                                    }
                                    await _perform(() async {
                                      final grant = link.session?.grant;
                                      final generation = link.generation;
                                      final text = can('history')
                                          ? (await link.inspect(
                                              id,
                                              'message',
                                              id: '${message.sequence}',
                                            )).items.single.body
                                          : message.text;
                                      if (mounted &&
                                          grant == link.session?.grant) {
                                        await page<void>(
                                          this.context,
                                          Reader(
                                            widget.bot.name,
                                            text,
                                            guard: link,
                                            valid: () =>
                                                link.session?.grant == grant &&
                                                generation == link.generation &&
                                                link.can('read'),
                                          ),
                                        );
                                      }
                                    });
                                  },
                                ),
                              for (final task in data.tasks)
                                TaskProgress(
                                  task: task,
                                  onOpen: can("history")
                                      ? () =>
                                            openTask(context, link, id, task.id)
                                      : null,
                                  onStop: can('stopTask')
                                      ? () => _stop({
                                          'kind': 'stopTask',
                                          'taskId': task.id,
                                        })
                                      : null,
                                ),
                              if (can('history'))
                                CupertinoButton(
                                  onPressed: () => openHistory(
                                    context,
                                    link,
                                    widget.bot,
                                    cite: _cite,
                                  ),
                                  child: Text(strings.loadEarlier),
                                ),
                              if (!desktop)
                                Text(
                                  can("core")
                                      ? strings.workPermission
                                      : strings.remoteHelp,
                                  style: Font.preview,
                                ),
                            ],
                          ),
                  ),
                  if (data != null && link.queued(id).isNotEmpty)
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${link.waiting(id) ? strings.remoteWaiting : strings.retainDraft} · ${link.queued(id)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Font.preview,
                          ),
                        ),
                        CupertinoButton(
                          padding: EdgeInsets.zero,
                          onPressed: link.acting
                              ? null
                              : () => link.cancelQueue(id),
                          child: Text(
                            link.waiting(id)
                                ? strings.cancelQueue
                                : strings.restore,
                            style: Font.preview,
                          ),
                        ),
                      ],
                    ),
                  if (selected != null)
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            selected.text,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        CupertinoButton(
                          onPressed: () => setState(() => quote = null),
                          child: Text(strings.cancel),
                        ),
                      ],
                    ),
                  if (data != null && can('send'))
                    ConstrainedBox(
                      constraints: DraftField.constraintsFor(constraints),
                      child: DraftField(
                        leading: CupertinoButton(
                          padding: EdgeInsets.zero,
                          onPressed: _more,
                          child: Icon(
                            CupertinoIcons.plus_circle,
                            semanticLabel: strings.moreActions,
                          ),
                        ),
                        status:
                            failure ??
                            (desktop
                                ? strings.remoteExecution
                                : strings.remoteTextOnly),
                        thread: thread,
                        botName: widget.bot.name,
                        onChanged: (text) {
                          try {
                            link.edit(id, text);
                            if (failure != null) setState(() => failure = null);
                          } on Exception {
                            setState(() => failure = strings.remoteFailure);
                          }
                        },
                        actions: [
                          CupertinoButton(
                            padding: EdgeInsets.zero,
                            onPressed: link.acting
                                ? null
                                : data.reply != null && selected == null
                                ? () => _perform(() async {
                                    final draft = thread.draft;
                                    bool valid() =>
                                        current() && thread.draft == draft;
                                    if (link.queued(id).isNotEmpty &&
                                        !link.waiting(id)) {
                                      throw Problem.busy;
                                    }
                                    if (await confirm(
                                          context,
                                          strings.queueDraft,
                                          [
                                            if (desktop)
                                              strings.remoteExecution
                                            else
                                              link.session?.recipient ?? '',
                                            draft,
                                          ].join('\n'),
                                          guard: link,
                                          valid: valid,
                                        ) &&
                                        mounted &&
                                        valid()) {
                                      link.enqueue(id);
                                    }
                                  })
                                : () => _perform(() {
                                    if (!current()) throw MessageChanged();
                                    return _send(
                                      quote: selected?.sequence,
                                      historical:
                                          selected != null && historical,
                                    );
                                  }),
                            child: Icon(
                              CupertinoIcons.arrow_up_circle_fill,
                              size: 32,
                              semanticLabel: strings.generate,
                            ),
                          ),
                        ],
                      ),
                    )
                  else if (data != null || failure != null)
                    ConstrainedBox(
                      constraints: DraftField.constraintsFor(constraints),
                      child: SingleChildScrollView(
                        child: Text(
                          failure ?? strings.remoteRead,
                          style: Font.preview,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _stop(Map<String, Object> action) async {
    if (await confirmStop(context) && mounted) {
      await _perform(() => _act(action));
    }
  }
}
