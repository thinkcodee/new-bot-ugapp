import 'package:new_bot_mobile/pairing/decision.dart';
import 'package:new_bot_mobile/settings/preferences.dart';
import 'package:new_bot_mobile/chat/conversation_search.dart';
import 'package:new_bot_mobile/handoff/handoff_page.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:new_bot_mobile/devices/bot_avatar.dart';
import 'package:new_bot_mobile/devices/device.dart';
import 'package:new_bot_mobile/devices/device_menu.dart';
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/handoff/handoffs.dart';
import 'package:new_bot_mobile/pairing/computer_link.dart';
import 'package:new_bot_mobile/pairing/shared_bots.dart';
import 'package:new_bot_mobile/pairing/task_detail.dart';
import 'package:new_bot_mobile/runtime/phone_scope.dart';
import 'package:new_bot_mobile/settings/sections.dart';
import 'package:new_bot_mobile/storage/phone_store.dart';
import 'package:new_bot_mobile/theme.dart';
import 'package:new_bot_mobile/ui/navigation.dart';

enum _Filter { all, decisions, tasks }

class Activity extends StatefulWidget {
  const Activity({
    super.key,
    required this.jobs,
    required this.links,
    required this.devices,
    required this.openLocal,
    required this.openQuestions,
    required this.select,
  });
  final Handoffs? jobs;
  final List<ComputerLink> links;
  final List<Device> devices;
  final ValueChanged<Bot> openLocal;
  final ValueChanged<Bot> openQuestions;
  final ValueChanged<Device> select;
  @override
  State<Activity> createState() => _ActivityState();
}

class _ActivityState extends State<Activity> {
  _Filter filter = _Filter.all;
  int receipts = 40;
  final expanded = <(String, String, String)>{};
  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final local = PhoneScope.of(context)!;
    return ListenableBuilder(
      listenable: Listenable.merge([widget.jobs, ...widget.links]),
      builder: (context, _) {
        var count = 0;
        final unavailable = <Widget>[];
        final decisions = <Widget>[],
            running = <Widget>[],
            finished = <Widget>[];
        final bots = {for (final b in local.bots) b.id: b};
        final received = <(String, String, String, String)>{};
        Widget row(Bot bot, String title, String detail, VoidCallback open) =>
            Entry(
              title,
              leading: BotAvatar(bot, size: 34),
              subtitle: detail,
              open: open,
            );
        for (final bot in bots.values) {
          final questions = local.phone.thread(bot).questions;
          if (questions.isEmpty) continue;
          count += questions.length;
          decisions.add(
            row(
              bot,
              questions.length == 1
                  ? questions.single.text
                  : s.decisionCount(questions.length),
              '${s.phone} · ${bot.label(s)}',
              () => widget.openQuestions(bot),
            ),
          );
        }
        if (local.active case final id?) {
          final bot = bots[id];
          if (bot != null) {
            running.add(
              row(
                bot,
                local.sending,
                '${s.phone} · ${bot.label(s)} · ${s.remoteRunning}',
                () => widget.openLocal(bot),
              ),
            );
          }
        }
        final requests = <Widget>[];
        final saved = widget.jobs == null
            ? <Handoff>[]
            : local.store.handoffs.recent(limit: receipts + 1);
        for (final job in saved.take(receipts)) {
          final bot = bots[job.origin];
          if (bot == null) continue;
          final task = job.task;
          if (task != null) {
            received.add((
              job.target.pin,
              job.target.grant,
              job.target.bot,
              task.id,
            ));
          }
          final status = task == null ? s.handoffCheck : progressLabel(s, task);
          requests.add(
            row(
              bot,
              job.task?.title ?? job.text,
              widget.jobs?.follows(job) == false
                  ? s.unfollowed
                  : '$status · ${job.target.label}',
              () =>
                  page<void>(context, ReceiptPage(widget.jobs!, job.operation)),
            ),
          );
        }
        if (saved.length > receipts) {
          requests.add(
            Entry(
              s.olderJobs,
              icon: CupertinoIcons.clock,
              open: () => setState(() => receipts += 40),
            ),
          );
        }
        for (final link in widget.links) {
          final device = link.computer, session = link.session;
          if (device == null) continue;
          if (session == null || !link.can('read')) {
            unavailable.add(
              Entry(
                device.label(s),
                subtitle: link.problem != null
                    ? s.offline
                    : device.isOnline
                    ? s.noAccess
                    : s.connecting,
                icon: CupertinoIcons.desktopcomputer,
                open: () => widget.select(device),
              ),
            );
            continue;
          }
          for (final item in session.threads.entries) {
            final bot = link.bot(item.key);
            final source = '${device.label(s)} · ${bot.label(s)}';
            void chat({bool questions = false}) => openRemoteChat(
              context,
              link,
              widget.devices,
              widget.select,
              bot.id,
              questions: questions,
            );
            final thread = item.value;
            final key = (device.id, session.grant, bot.id);
            final questions = thread.questions;
            count += questions.length;
            if (questions.isNotEmpty) {
              decisions.add(
                Entry(
                  bot.label(s),
                  leading: BotAvatar(bot, size: 34),
                  subtitle: device.label(s),
                  hint: '${questions.length}',
                  open: questions.length == 1
                      ? () => page<void>(
                          context,
                          DecisionPage(link, bot.id, questions.single),
                        )
                      : () => setState(() {
                          if (!expanded.add(key)) expanded.remove(key);
                        }),
                ),
              );
              if (questions.length == 1 || expanded.contains(key)) {
                for (final question in questions) {
                  decisions.add(
                    Entry(
                      question.text,
                      icon: CupertinoIcons.chat_bubble,
                      open: () {
                        if (link.session?.grant != session.grant) return;
                        page<void>(
                          context,
                          DecisionPage(link, bot.id, question),
                        );
                      },
                    ),
                  );
                }
              }
            }
            for (final task in thread.tasks) {
              if (received.contains((
                device.id,
                session.grant,
                bot.id,
                task.id,
              ))) {
                continue;
              }
              final active =
                  task.status == 'waiting' || task.status == 'running';
              (active ? running : finished).add(
                row(bot, task.title, '${progressLabel(s, task)} · $source', () {
                  if (link.session?.grant != session.grant) return;
                  if (link.can('history')) {
                    openTask(context, link, bot.id, task.id, jobs: widget.jobs);
                  } else {
                    chat();
                  }
                }),
              );
            }
          }
        }
        for (final task in local.store.recentTasks()) {
          final bot = bots[task.bot];
          if (bot != null) {
            finished.add(
              row(
                bot,
                task.text,
                '${s.remoteDone} · ${s.phone} · ${bot.label(s)}',
                () => page<bool>(
                  context,
                  MessageContext(
                    local,
                    bot,
                    task.seq,
                    widget.jobs,
                    latest: false,
                  ),
                ),
              ),
            );
          }
        }
        final visible = [
          if (filter != _Filter.tasks && decisions.isNotEmpty)
            Section(
              decisions,
              label: filter == _Filter.all
                  ? '${s.waitingForYou} · $count'
                  : null,
              inset: 60,
            ),
          if (filter != _Filter.decisions) ...[
            if (requests.isNotEmpty)
              Section(requests, label: s.phoneJobs, inset: 60),
            if (running.isNotEmpty)
              Section(running, label: s.remoteRunning, inset: 60),
            if (finished.isNotEmpty)
              Section(finished, label: s.taskFinished, inset: 60),
          ],
        ];
        return Column(
          children: [
            PageTitle(
              s.recent,
              trailing: CupertinoButton(
                padding: EdgeInsets.zero,
                onPressed: () => page<void>(context, const Alerts()),
                child: Icon(
                  CupertinoIcons.bell,
                  color: Palette.ink.resolveFrom(context),
                  semanticLabel: s.notifications,
                ),
              ),
            ),
            Expanded(
              child: ListView(
                key: const PageStorageKey('activity'),
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                children: [
                  Options(
                    {
                      _Filter.all: s.all,
                      _Filter.decisions: s.waitingForYou,
                      _Filter.tasks: s.tasks,
                    },
                    filter,
                    (value) => setState(() => filter = value),
                  ),
                  if (visible.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 52,
                        horizontal: 18,
                      ),
                      child: Column(
                        children: [
                          Icon(
                            CupertinoIcons.waveform_path_ecg,
                            size: 36,
                            color: Palette.soft.resolveFrom(context),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            switch (filter) {
                              _Filter.all => s.noActivity,
                              _Filter.decisions => s.noQuestions,
                              _Filter.tasks => s.noTasks,
                            },
                            style: Font.name,
                            textAlign: TextAlign.center,
                          ),
                          if (filter == _Filter.all) ...[
                            const SizedBox(height: 10),
                            Text(
                              s.activityHint,
                              style: Font.preview.copyWith(
                                color: Palette.soft.resolveFrom(context),
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ...visible,
                  if (unavailable.isNotEmpty)
                    Section(unavailable, label: s.pendingSync),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
