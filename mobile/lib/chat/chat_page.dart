import 'package:new_bot_mobile/handoff/handoff_page.dart';
import 'package:new_bot_mobile/handoff/handoffs.dart';
import 'package:new_bot_mobile/runtime/phone_scope.dart';
import 'package:new_bot_mobile/chat/chrome.dart';
import 'package:new_bot_mobile/pairing/decision_island.dart';
import 'package:new_bot_mobile/pairing/decision_source.dart';
import 'package:new_bot_mobile/chat/message_swipe.dart';
import 'package:new_bot_mobile/chat/local_actions.dart';
import 'package:new_bot_mobile/chat/materials.dart';
import 'package:new_bot_mobile/chat/panel.dart';
import 'package:new_bot_mobile/chat/reading.dart';
import 'package:new_bot_mobile/runtime/model_page.dart';
import 'package:new_bot_mobile/runtime/phone_runtime.dart';
import 'package:new_bot_mobile/storage/phone_store.dart';
import 'package:new_bot_mobile/chat/local_composer.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:new_bot_mobile/chat/draft_field.dart';
import 'package:new_bot_mobile/devices/bot_avatar.dart';
import 'package:new_bot_mobile/devices/device.dart';

import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/theme.dart';
import 'package:new_bot_mobile/ui/dialogs.dart';
import 'package:new_bot_mobile/ui/navigation.dart';

class ChatPage extends StatelessWidget {
  const ChatPage({
    super.key,
    required this.devices,
    required this.device,
    required this.bot,
    required this.action,
    this.handoffs,
    this.showQuestions = false,
  });

  final List<Device> devices;
  final Device device;
  final Bot bot;
  final Widget? action;
  final Handoffs? handoffs;
  final bool showQuestions;

  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context);
    final local = device.isLocal ? PhoneScope.of(context) : null;
    final bot =
        local?.bots.where((item) => item.id == this.bot.id).firstOrNull ??
        this.bot;
    final thread = device.thread(bot);
    final partial = local?.active == bot.id ? local?.partial ?? '' : '';
    return CupertinoPageScaffold(
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => ListenableBuilder(
            listenable: Listenable.merge([thread, handoffs]),
            builder: (context, _) {
              final jobs = device.isLocal ? handoffs?.forBot(bot.id) : null;
              final active = [
                for (final job in jobs ?? const <Handoff>[])
                  if (isPending(job) && handoffs?.follows(job) == true) job,
              ];
              final empty =
                  thread.history.isEmpty &&
                  local?.active != bot.id &&
                  partial.isEmpty &&
                  (jobs == null || jobs.isEmpty);
              final notice = local == null
                  ? null
                  : LocalComposer.notice(local, bot, strings);
              final children = <Widget>[
                Container(height: 1, color: Palette.line.resolveFrom(context)),
                Expanded(
                  child: empty
                      ? notice == null
                            ? _EmptyChat(bot: bot, local: local)
                            : Center(child: DraftNotice(notice))
                      : _History(
                          thread: thread,
                          partial: partial,
                          bot: bot,
                          local: local,
                          service: handoffs,
                          jobs: jobs ?? const [],
                        ),
                ),
                if (local != null) DraftImage(local, bot.id),
                ConstrainedBox(
                  constraints: DraftField.constraintsFor(constraints),
                  child: local != null
                      ? LocalComposer(
                          runtime: local,
                          more: () =>
                              localActions(context, local, bot, handoffs),
                          bot: bot,
                          status: empty ? null : notice,
                        )
                      : DraftField(thread: thread, botName: bot.label(strings)),
                ),
              ];
              return _conversation(context, bot, local, active, children);
            },
          ),
        ),
      ),
    );
  }

  Widget _conversation(
    BuildContext context,
    Bot current,
    PhoneRuntime? local,
    List<Handoff> active,
    List<Widget> children,
  ) {
    if (local == null) {
      return Column(
        children: [
          ChatHeader(current, device, devices, action: action),
          ...children,
        ],
      );
    }
    final strings = Strings.of(context);
    final count =
        active.length + (local.active == current.id && local.shortTask ? 1 : 0);
    void open() =>
        showPanel(context, current, device, local: local, jobs: handoffs);
    return DecisionIsland(
      key: ValueKey((local, current.id)),
      source: PhoneDecisions(local, current),
      bot: current,
      device: device,
      devices: devices,
      initiallyOpen: showQuestions,
      panel: open,
      fallback: count == 0
          ? null
          : (
              label: count == 1
                  ? active.firstOrNull?.task?.title ?? strings.remoteRunning
                  : strings.taskCount(count),
              running: true,
              open: open,
            ),
      children: children,
    );
  }
}

class _EmptyChat extends StatelessWidget {
  const _EmptyChat({required this.bot, this.local});
  final PhoneRuntime? local;
  final Bot bot;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 34, vertical: 18),
      child: Column(
        children: [
          BotAvatar(bot, size: 80),
          const SizedBox(height: 16),
          Text(
            local == null
                ? Strings.of(context).draftHelp
                : Strings.of(context).localIntro,
            textAlign: TextAlign.center,
            style: Font.preview.copyWith(
              color: Palette.soft.resolveFrom(context),
            ),
          ),
          if (local case final runtime?)
            Wrap(
              alignment: WrapAlignment.center,
              children: [
                CupertinoButton(
                  onPressed: () =>
                      page<void>(context, ModelPage(runtime, bot.id)),
                  child: Text(Strings.of(context).enableModel),
                ),
                CupertinoButton(
                  onPressed: () => retain(
                    context,
                    runtime,
                    bot.id,
                    runtime.phone.thread(bot).draft,
                  ),
                  child: Text(Strings.of(context).keepText),
                ),
                if (runtime.phone.thread(bot).draft.isEmpty)
                  CupertinoButton(
                    onPressed: () => appendDraft(
                      runtime,
                      bot.id,
                      Strings.of(context).sampleText,
                    ),
                    child: Text(Strings.of(context).sample),
                  ),
              ],
            ),
        ],
      ),
    ),
  );
}

class _History extends StatefulWidget {
  const _History({
    required this.thread,
    required this.partial,
    required this.local,
    required this.bot,
    required this.service,
    required this.jobs,
  });
  final PhoneRuntime? local;
  final Bot bot;
  final Handoffs? service;
  final List<Handoff> jobs;
  final String partial;
  final Thread thread;

  @override
  State<_History> createState() => _HistoryState();
}

class _HistoryState extends State<_History> {
  late final scroll = ScrollController(
    initialScrollOffset: widget.thread.scrollOffset,
    keepScrollOffset: false,
  )..addListener(_rememberOffset);

  void _rememberOffset() {
    if (!scroll.position.outOfRange) widget.thread.scrollOffset = scroll.offset;
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  final selected = <int>{};
  int? revealed;

  Future<void> remove(Set<int> sequences) async {
    final local = widget.local;
    if (local == null || sequences.isEmpty) return;
    setState(() => revealed = null);
    final strings = Strings.of(context);
    final confirmed = await confirm(
      context,
      strings.removeItem,
      strings.deleteMessages,
      destructive: true,
    );
    if (!mounted || !confirmed) return;
    try {
      local.store.removeMessages(widget.bot.id, sequences);
      local.refresh(widget.bot.id, removed: sequences);
      if (mounted) setState(selected.clear);
    } on Exception {
      if (mounted) await notice(context, strings.localError);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context);
    final local = widget.local;
    final bot = widget.bot;
    final thread = widget.thread;
    final jobs = widget.jobs;
    final service = widget.service;
    final messages = thread.history;
    final rows = <Object>[];
    if (local != null &&
        messages.length >= 60 &&
        local.store
            .history(bot.id, before: messages.first.sequence, limit: 1)
            .isNotEmpty) {
      rows.add(
        CupertinoButton(
          onPressed: () => local.refresh(bot.id, earlier: true),
          child: Text(strings.loadEarlier),
        ),
      );
    }
    if (jobs.any((job) => job.anchor == null)) {
      rows.add(Text(strings.olderJobs, style: Font.preview));
    }
    final remaining = jobs.reversed.toList()
      ..sort(
        (left, right) => (left.anchor ?? -1).compareTo(right.anchor ?? -1),
      );
    for (final message in messages) {
      while (remaining.isNotEmpty &&
          (remaining.first.anchor ?? 0) < message.sequence) {
        rows.add(remaining.removeAt(0));
      }
      rows.add(message);
    }
    rows.addAll(remaining);
    if (local?.active == bot.id) {
      rows.add(Bubble(local!.sending, mine: true, bot: bot));
    }
    if (widget.partial.isNotEmpty) {
      rows.add(Bubble(widget.partial, mine: false));
    }
    void toggle(int seq) => setState(() {
      if (!selected.remove(seq)) selected.add(seq);
    });
    String selection() => messages
        .where((row) => selected.contains(row.sequence))
        .map((row) => row.text)
        .join('\n\n');
    return Column(
      children: [
        Expanded(
          child: ListView.builder(
            controller: scroll,
            reverse: true,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            itemCount: rows.length,
            itemBuilder: (context, index) {
              final row = rows[rows.length - index - 1];
              if (row is Widget) return row;
              if (row is Handoff && service != null) {
                return HandoffCard(
                  key: ValueKey(row.operation),
                  service: service,
                  item: row,
                );
              }
              final message = row as Message;
              final sequence = message.sequence;
              final bubble = Bubble(
                message.text,
                mine: message.isUser,
                bot: bot,
                at: message.at,
                model: message.model,
                selected: selected.contains(sequence),
                onTap: selected.isEmpty ? null : () => toggle(sequence),
                onHold: local == null
                    ? null
                    : () {
                        if (selected.isNotEmpty) {
                          toggle(sequence);
                          return;
                        }
                        localActions(
                          context,
                          local,
                          bot,
                          service,
                          content: message.text,
                          anchor: sequence,
                          select: () => toggle(sequence),
                          remove: () => remove({sequence}),
                        );
                      },
              );
              if (local == null || selected.isNotEmpty) return bubble;
              return MessageSwipe(
                key: ValueKey(message.id),
                open: revealed == sequence,
                onOpen: (open) {
                  if (open || revealed == sequence) {
                    setState(() => revealed = open ? sequence : null);
                  }
                },
                remove: () => remove({sequence}),
                child: bubble,
              );
            },
          ),
        ),
        if (selected.isNotEmpty && local != null)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                CupertinoButton(
                  onPressed: () => setState(selected.clear),
                  child: Text(strings.cancel),
                ),
                CupertinoButton(
                  onPressed: () => localActions(
                    context,
                    local,
                    bot,
                    service,
                    content: selection(),
                    anchor: messages
                        .where((row) => selected.contains(row.sequence))
                        .lastOrNull
                        ?.sequence,
                  ),
                  child: Text('${strings.moreActions} (${selected.length})'),
                ),
                CupertinoButton(
                  onPressed: () => remove({...selected}),
                  child: Text(strings.removeItem),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
