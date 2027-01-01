import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:new_bot_mobile/chat/chrome.dart';
import 'package:new_bot_mobile/devices/device.dart';
import 'package:new_bot_mobile/devices/device_menu.dart';
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/pairing/decision_source.dart';
import 'package:new_bot_mobile/pairing/decision_choices.dart';
import 'package:new_bot_mobile/pairing/live_decisions.dart';
import 'package:new_bot_mobile/runtime/phone_scope.dart';
import 'package:new_bot_mobile/settings/preferences.dart';
import 'package:new_bot_mobile/pairing/session.dart';
import 'package:new_bot_mobile/pairing/task_detail.dart';
import 'package:new_bot_mobile/pairing/workspace.dart';
import 'package:new_bot_mobile/theme.dart';

class DecisionIsland extends StatefulWidget {
  const DecisionIsland({
    super.key,
    required this.source,
    this.fallback,
    required this.bot,
    required this.device,
    required this.devices,
    required this.initiallyOpen,
    required this.children,
    this.panel,
  });

  final DecisionSource source;
  final ChatActivity? fallback;
  final Bot bot;
  final Device device;
  final List<Device> devices;
  final bool initiallyOpen;
  final List<Widget> children;
  final VoidCallback? panel;

  @override
  State<DecisionIsland> createState() => _DecisionIslandState();
}

class _DecisionIslandState extends State<DecisionIsland> {
  late final live = LiveDecisions(source.link, id, () => _toggle(true), () {
    if (mounted) setState(() {});
  });
  DecisionSource get source => widget.source;
  String get id => widget.bot.id;
  List<Question> get questions => source.questions;
  Object get identity => source.identity;
  late var owner = identity;
  late bool expanded = widget.initiallyOpen;
  bool list = false, failed = false, submitting = false;
  Question? selected, ignored;
  Timer? expiry;
  final drafts = <(int, int), String>{};
  final accepted = <(int, int)>{};

  List<Question> get pending =>
      questions.where((q) => !accepted.contains((q.seq, q.at))).toList();
  bool get busy => source.busy || submitting;
  bool valid(Question question) =>
      identity == owner && questions.any(question.matches);

  @override
  void didUpdateWidget(DecisionIsland oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (owner != identity || !source.available) {
      owner = identity;
      selected = ignored = null;
      list = expanded = failed = false;
      accepted.clear();
      drafts.clear();
      expiry?.cancel();
    }
    final keys = {for (final q in questions) (q.seq, q.at)};
    accepted.retainAll(keys);
    drafts.removeWhere((key, value) => !keys.contains(key) || !source.canWrite);
    if (!source.canRestore) ignored = null;
    if (selected case final current? when !valid(current)) {
      drafts.remove((current.seq, current.at));
      selected = null;
      failed = false;
    }
    if (pending.isEmpty && !submitting) {
      if (source.tasks.isEmpty) expanded = false;
      list = false;
    }
  }

  @override
  void dispose() {
    live.close();
    expiry?.cancel();
    super.dispose();
  }

  void _toggle(bool show) {
    FocusScope.of(context).unfocus();
    setState(() {
      expanded = show;
      list = failed = false;
      selected ??= pending.firstOrNull;
    });
  }

  void _select(Question question) {
    setState(() {
      selected = question;
      list = failed = false;
    });
  }

  Future<void> _respond(
    Question question, {
    String? text,
    bool free = false,
    bool restore = false,
  }) async {
    final key = (question.seq, question.at);
    if (busy || owner != identity || !source.canIgnore || !source.available) {
      return;
    }
    if (restore) {
      if (!source.canRestore || ignored != question) return;
    } else if (!valid(question) ||
        accepted.contains(key) ||
        text != null &&
            (!source.canAnswer ||
                source.replying ||
                free && !source.canWrite)) {
      return;
    }
    final before = pending;
    final index = before.indexWhere(question.matches);
    final started = identity;
    setState(() {
      submitting = true;
      failed = false;
    });
    try {
      await source.respond(question, text, free: free, restore: restore);
      if (!mounted || identity != started || !source.available) return;
      if (restore) {
        accepted.remove(key);
        ignored = null;
        expiry?.cancel();
        return;
      }
      if (valid(question)) accepted.add(key);
      drafts.remove(key);
      if (text == null && source.canRestore) {
        ignored = question;
        expiry?.cancel();
        expiry = Timer(const Duration(seconds: 4), () {
          if (mounted) setState(() => ignored = null);
        });
      }
      final next = pending;
      selected = next.isEmpty ? null : next[index % next.length];
      list = false;
      if (next.isEmpty) expanded = false;
    } on Exception {
      if (mounted && identity == started) failed = true;
    } finally {
      if (mounted) setState(() => submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context);
    final queue = pending;
    final visible = ModalRoute.isCurrentOf(context) ?? true;
    final local = PhoneScope.of(context);
    final allowed = local == null || Alert.question.enabled(local);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        live.update(
          queue.length,
          strings,
          visible: visible,
          allowed: allowed,
          phone: local?.store,
        );
      }
    });
    final tasks = source.tasks.toList();
    final label = switch (queue.length) {
      0 => switch (tasks.length) {
        0 => null,
        1 =>
          tasks.first.stopping || tasks.first.status == 'waiting'
              ? progressLabel(strings, tasks.first)
              : tasks.first.title,
        _ => strings.taskCount(tasks.length),
      },
      1
          when queue.first.text.characters.length <= 12 &&
              !queue.first.text.contains('\n') =>
        queue.first.text,
      _ => strings.decisionCount(queue.length),
    };
    final open = expanded && label != null;
    final header = ChatHeader(
      widget.bot,
      widget.device,
      widget.devices,
      panel: widget.panel,
      live: live.live && queue.isNotEmpty,
      isConnecting: source.connecting,
      activity: label == null
          ? widget.fallback
          : (label: label, running: queue.isEmpty, open: () => _toggle(true)),
    );
    return PopScope<Device>(
      canPop: !open,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && open) _toggle(false);
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          ExcludeSemantics(
            excluding: open,
            child: Column(children: [header, ...widget.children]),
          ),
          if (label != null)
            IgnorePointer(
              ignoring: !open,
              child: AnimatedSwitcher(
                key: ValueKey((
                  owner,
                  source.canIgnore,
                  source.canAnswer,
                  source.canWrite,
                )),
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : menuDuration,
                switchInCurve: menuCurve,
                switchOutCurve: Curves.easeIn,
                transitionBuilder: _transition,
                child: open ? _overlay(context, strings, queue, tasks) : null,
              ),
            ),
          if (ignored case final item? when source.canRestore)
            DecisionUndo(
              failure: failed ? source.failure(strings) : null,
              restore: busy ? null : () => _respond(item, restore: true),
            ),
        ],
      ),
    );
  }

  static Widget _transition(Widget child, Animation<double> animation) =>
      FadeTransition(
        opacity: animation,
        child: ScaleTransition(
          alignment: Alignment.topCenter,
          scale: Tween(begin: .96, end: 1.0).animate(animation),
          child: child,
        ),
      );

  Widget _overlay(
    BuildContext context,
    Strings strings,
    List<Question> queue,
    List<Progress> tasks,
  ) {
    final link = source.link;
    final index = queue
        .indexWhere((q) => selected?.matches(q) == true)
        .clamp(0, queue.isEmpty ? 0 : queue.length - 1);
    final current = queue.isEmpty ? null : queue[index];
    final writing =
        current != null && drafts.containsKey((current.seq, current.at));
    final browsing = list && queue.isNotEmpty;
    double distance = 0;
    double vertical = 0;
    return Stack(
      fit: StackFit.expand,
      children: [
        ModalBarrier(
          color: CupertinoColors.black.withValues(alpha: .08),
          semanticsLabel: strings.foldDecisions,
          onDismiss: () => _toggle(false),
        ),
        Align(
          alignment: Alignment.topCenter,
          child: GestureDetector(
            onVerticalDragStart: (_) => vertical = 0,
            onVerticalDragUpdate: (details) => vertical += details.delta.dy,
            onVerticalDragEnd: (_) {
              if (vertical < -42 && !writing) _toggle(false);
            },
            onHorizontalDragStart: (_) => distance = 0,
            onHorizontalDragUpdate: (details) => distance += details.delta.dx,
            onHorizontalDragEnd: (_) {
              if (!busy &&
                  !browsing &&
                  !writing &&
                  queue.length > 1 &&
                  distance.abs() > 42) {
                _select(
                  queue[(index + (distance < 0 ? 1 : -1)) % queue.length],
                );
              }
            },
            child: Container(
              constraints: const BoxConstraints(maxWidth: 460),
              margin: const EdgeInsets.fromLTRB(10, 6, 10, 10),
              decoration: const BoxDecoration(
                color: Palette.island,
                borderRadius: BorderRadius.all(Radius.circular(28)),
                boxShadow: menuShadow,
              ),
              child: SingleChildScrollView(
                key: ValueKey((current?.seq, browsing)),
                padding: const EdgeInsets.fromLTRB(14, 6, 12, 10),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: DeviceMenu(
                              current: widget.device,
                              devices: widget.devices,
                              onChanged: (device) =>
                                  Navigator.pop(context, device),
                              child: ChatIdentity(
                                widget.bot,
                                widget.device,
                                expanded: true,
                              ),
                            ),
                          ),
                        ),
                        if (queue.length > 1 ||
                            queue.isNotEmpty && link?.can('history') == true)
                          CupertinoButton(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            onPressed: busy
                                ? null
                                : () => setState(() => list = !list),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  browsing
                                      ? CupertinoIcons.arrow_left
                                      : CupertinoIcons.list_bullet,
                                  semanticLabel: browsing
                                      ? strings.back
                                      : strings.allQuestions,
                                  size: 17,
                                  color: Palette.islandDetail,
                                ),
                                if (!browsing && queue.length > 1) ...[
                                  const SizedBox(width: 5),
                                  Text(
                                    [index + 1, queue.length].join(' / '),
                                    style: Font.preview.copyWith(
                                      color: Palette.islandDetail,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        CupertinoButton(
                          padding: EdgeInsets.zero,
                          onPressed: () => _toggle(false),
                          child: Icon(
                            CupertinoIcons.chevron_up,
                            semanticLabel: strings.foldDecisions,
                            color: CupertinoColors.white,
                            size: 16,
                          ),
                        ),
                      ],
                    ),
                    if (current != null &&
                        source.canAnswer &&
                        link?.can('execute') == true)
                      Text(
                        strings.remoteExecution,
                        style: Font.preview.copyWith(
                          color: Palette.islandDetail,
                        ),
                      ),
                    if (browsing) ...[
                      for (final question in queue)
                        CupertinoButton(
                          alignment: Alignment.centerLeft,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 10,
                          ),
                          onPressed: () => _select(question),
                          child: Text(
                            question.text,
                            style: Font.name.copyWith(
                              color: CupertinoColors.white,
                            ),
                          ),
                        ),
                      if (link != null && link.can('history'))
                        CupertinoButton(
                          onPressed: () => openHistory(
                            context,
                            link,
                            widget.bot,
                            questions: true,
                          ),
                          child: Text(
                            strings.allQuestions,
                            style: Font.preview.copyWith(
                              color: Palette.islandDetail,
                            ),
                          ),
                        ),
                    ] else if (current != null)
                      DecisionChoices(
                        key: ValueKey((current.seq, current.at)),
                        question: current,
                        canAnswer: source.canAnswer,
                        canWrite: source.canWrite,
                        canIgnore: source.canIgnore,
                        busy: busy,
                        replying: source.replying,
                        hint: source.hint(strings),
                        draft: drafts[(current.seq, current.at)],
                        edit: (value) => setState(() {
                          if (value == null) {
                            drafts.remove((current.seq, current.at));
                          } else {
                            drafts[(current.seq, current.at)] = value;
                          }
                        }),
                        answer: (text, free) =>
                            _respond(current, text: text, free: free),
                        ignore: () => _respond(current),
                      )
                    else
                      for (final task in tasks)
                        CupertinoButton(
                          padding: const EdgeInsets.all(8),
                          alignment: Alignment.centerLeft,
                          onPressed: link != null && link.can('history')
                              ? () => openTask(context, link, id, task.id)
                              : null,
                          child: Text(
                            [
                              task.title,
                              progressLabel(strings, task),
                              if (task.step > 0)
                                strings.progressStep(task.step),
                            ].join(' · '),
                            style: Font.name.copyWith(
                              color: CupertinoColors.white,
                            ),
                          ),
                        ),
                    if (failed)
                      Text(
                        source.failure(strings),
                        style: Font.preview.copyWith(
                          color: Palette.islandDetail,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
