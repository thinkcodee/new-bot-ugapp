part of 'navigation.dart';

class ActivityAlerts extends StatefulWidget {
  const ActivityAlerts({
    super.key,
    required this.local,
    required this.links,
    required this.devices,
    required this.select,
    required this.openQuestions,
    required this.jobs,
    required this.child,
  });
  final PhoneRuntime local;
  final List<ComputerLink> links;
  final List<Device> devices;
  final ValueChanged<Device> select;
  final ValueChanged<Bot> openQuestions;
  final Handoffs? jobs;
  final Widget child;
  @override
  State<ActivityAlerts> createState() => _ActivityAlertsState();
}

typedef _Record = ({
  String grant,
  Set<(String, int, int)> questions,
  Set<(String, String)> active,
});

class _ActivityAlertsState extends State<ActivityAlerts> {
  final previous = <ComputerLink, _Record>{};
  Set<String>? handoffs;
  String? activeBot;
  OverlayEntry? banner;
  Timer? timer;
  PhoneRuntime get local => widget.local;
  bool get enabled => local.store.option('alert/system') == 'on';
  late final events = Listenable.merge([widget.jobs, ...widget.links]);
  late final AppLifecycleListener lifecycle;
  late Strings strings;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    strings = Strings.of(context);
  }

  @override
  void initState() {
    super.initState();
    events.addListener(_check);
    local.addListener(_checkLocal);
    LiveDecisions.listen(local.store, (target) {
      if (mounted) unawaited(_open(target));
    });
    lifecycle = AppLifecycleListener(onHide: _away, onResume: _resume);
    alertChannel.setMethodCallHandler((call) async {
      if (call.method == 'available') await _take();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _resume();
    });
    _check();
  }

  void _clear() {
    timer?.cancel();
    banner?.remove();
    banner?.dispose();
    banner = null;
  }

  @override
  void dispose() {
    LiveDecisions.stopListening();
    alertChannel.setMethodCallHandler(null);
    events.removeListener(_check);
    local.removeListener(_checkLocal);
    lifecycle.dispose();
    _clear();
    super.dispose();
  }

  void _resume() {
    if (!enabled) return;
    unawaited(systemAlert<void>('cancel'));
    unawaited(_take());
    unawaited(_permission());
  }

  Future<void> _permission() async {
    final allowed = await systemAlert<bool>('allowed');
    if (mounted && enabled && allowed == false) {
      AlertTarget.clear(local.store);
      local.change('alert/system', 'off');
      await systemAlert<void>('clear');
    }
  }

  void _away() {
    _clear();
    if (!enabled) return;
    final job = local.store.handoffs.pending().firstOrNull;
    if (job != null) {
      _post(AlertTarget('receipt', job.origin, job.operation), later: true);
      return;
    }
    for (final row in previous.entries) {
      final task = row.value.active
          .where(
            (task) => !local.store.handoffs.tracks(
              row.key.computer?.id ?? '',
              row.value.grant,
              task.$1,
              task.$2,
            ),
          )
          .firstOrNull;
      if (task != null) {
        _post(
          AlertTarget(
            'task',
            task.$1,
            task.$2,
            pin: row.key.computer?.id,
            grant: row.value.grant,
          ),
          later: true,
        );
        return;
      }
      final ask = row.value.questions.firstOrNull;
      if (ask != null) {
        _post(
          AlertTarget(
            'question',
            ask.$1,
            '${ask.$2}',
            pin: row.key.computer?.id,
            grant: row.value.grant,
            at: ask.$3,
          ),
          later: true,
        );
        return;
      }
    }
  }

  void _post(AlertTarget target, {bool later = false}) {
    if (!enabled) return;
    try {
      unawaited(
        systemAlert<void>(later ? 'schedule' : 'show', {
          'token': target.save(local.store),
          'title': strings.appName,
          'body': target.question
              ? strings.actionNeeded
              : later
              ? strings.alertFollow
              : strings.taskEnded,
          'channel': strings.notifications,
        }),
      );
    } on Exception {
      return;
    }
  }

  Future<void> _take() async {
    final token = await systemAlert<String>('take');
    if (!mounted || !enabled || token == null) return;
    final target = AlertTarget.take(local.store, token);
    if (target != null) await _open(target);
  }

  Future<void> _open(AlertTarget target) async {
    _clear();
    final jobs = widget.jobs;
    final bot = local.bots.where((item) => item.id == target.bot).firstOrNull;
    if (target.kind == 'island' && target.pin == null && target.grant == null) {
      if (bot != null &&
          Alert.question.enabled(local) &&
          local.phone.thread(bot).questions.isNotEmpty) {
        if (!LiveDecisions.reopen(null, bot.id)) widget.openQuestions(bot);
        return;
      }
    } else if (target.kind == 'local' && bot != null) {
      final seq = int.tryParse(target.ref);
      if (seq != null && local.store.around(bot.id, seq).isNotEmpty) {
        await page<bool>(
          context,
          MessageContext(local, bot, seq, jobs, latest: false),
        );
        return;
      }
    } else if (target.kind == 'receipt' && jobs != null && bot != null) {
      final job = jobs.receipt(target.ref);
      if (job != null && job.origin == bot.id && jobs.follows(job)) {
        await page<void>(context, ReceiptPage(jobs, target.ref));
        return;
      }
    } else if (target.pin != null && target.grant != null) {
      // A notification can open the app before a saved connection is restored.
      for (var attempt = 0; attempt < 30 && mounted; attempt++) {
        final link = widget.links
            .where((link) => link.computer?.id == target.pin)
            .firstOrNull;
        if (link?.session != null || link?.problem != null) break;
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
      if (!mounted) return;
      final link = widget.links
          .where((link) => link.computer?.id == target.pin)
          .firstOrNull;
      if (link != null &&
          link.session?.grant == target.grant &&
          link.can('read') &&
          link.names.containsKey(target.bot)) {
        if (target.kind == 'island') {
          if (Alert.question.enabled(local) &&
              link.session?.threads[target.bot]?.questions.isNotEmpty == true) {
            if (!LiveDecisions.reopen(link, target.bot)) {
              await openRemoteChat(
                context,
                link,
                widget.devices,
                widget.select,
                target.bot,
                questions: true,
              );
            }
            return;
          }
        } else if (target.question) {
          final item = link.session?.threads[target.bot]?.questions
              .where((q) => '${q.seq}' == target.ref && q.at == target.at)
              .firstOrNull;
          if (item != null) {
            await page<void>(context, DecisionPage(link, target.bot, item));
            return;
          }
        } else if (link.can('history')) {
          await openTask(context, link, target.bot, target.ref);
          return;
        } else {
          final task = link.session?.threads[target.bot]?.tasks
              .where((t) => t.id == target.ref)
              .firstOrNull;
          if (task != null) {
            final generation = link.generation;
            await page<void>(
              context,
              Reader(
                task.title,
                task.result ?? progressLabel(strings, task),
                guard: link,
                valid: () =>
                    link.generation == generation &&
                    link.session?.grant == target.grant &&
                    link.can('read') &&
                    link.names.containsKey(target.bot),
              ),
            );
            return;
          }
        }
      }
    }
    if (mounted) await notice(context, strings.alertExpired);
  }

  void _checkLocal() {
    if (activeBot == local.active || local.active != null && !local.shortTask) {
      return;
    }
    _check();
  }

  void _check() {
    if (!mounted) return;

    AlertTarget? target;
    if (activeBot != null && local.active == null && local.failure == null) {
      final id = activeBot!;
      final seq = local.phone.thread(Bot(id, '')).history.lastOrNull?.sequence;
      if (seq != null) target = AlertTarget('local', id, '$seq');
    }
    activeBot = local.active;
    if (!local.shortTask) activeBot = null;
    if (widget.jobs != null) {
      final current = local.store.handoffs
          .pending()
          .map((job) => job.operation)
          .toSet();
      for (final id in handoffs?.difference(current) ?? <String>{}) {
        final job = widget.jobs?.receipt(id);
        if (job != null && !isPending(job) && widget.jobs!.follows(job)) {
          target = AlertTarget('receipt', job.origin, id);
        }
      }
      handoffs = current;
    }
    for (final link in widget.links) {
      final session = link.session;
      if (session == null) {
        if (link.computer == null) previous.remove(link);
        continue;
      }
      final old = previous[link];
      final questions = <(String, int, int)>{}, active = <(String, String)>{};
      final same = old != null && old.grant == session.grant;
      for (final row in session.threads.entries) {
        for (final question in row.value.questions) {
          final key = (row.key, question.seq, question.at);
          questions.add(key);
          if (same &&
              !old.questions.contains(key) &&
              !LiveDecisions.showing(link, row.key)) {
            target = AlertTarget(
              'question',
              row.key,
              '${question.seq}',
              at: question.at,
              pin: link.computer?.id,
              grant: session.grant,
            );
          }
        }
        for (final task in row.value.tasks) {
          final key = (row.key, task.id);
          if (task.status == 'waiting' || task.status == 'running') {
            active.add(key);
          } else if (target == null &&
              same &&
              old.active.contains(key) &&
              !local.store.handoffs.tracks(
                link.computer?.id ?? '',
                session.grant,
                row.key,
                task.id,
              )) {
            target = AlertTarget(
              'task',
              row.key,
              task.id,
              pin: link.computer?.id,
              grant: session.grant,
            );
          }
        }
      }
      previous[link] = (
        grant: session.grant,
        questions: questions,
        active: active,
      );
    }
    if (target != null) _present(target);
  }

  void _present(AlertTarget target) {
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      _post(target);
      return;
    }
    if (!(target.question ? Alert.question : Alert.task).enabled(local)) return;
    _clear();
    if (Alert.sound.enabled(local)) {
      unawaited(SystemSound.play(SystemSoundType.alert));
    }
    banner = OverlayEntry(
      builder: (context) => Positioned(
        top: 0,
        left: 14,
        right: 14,
        child: SafeArea(
          bottom: false,
          child: Semantics(
            liveRegion: true,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Palette.surface.resolveFrom(context),
                borderRadius: cardRadius,
                boxShadow: menuShadow,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: CupertinoButton(
                      padding: const EdgeInsets.all(12),
                      onPressed: () => _open(target),
                      child: Row(
                        children: [
                          const Icon(CupertinoIcons.bell, size: 19),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              target.question
                                  ? strings.actionNeeded
                                  : strings.taskEnded,
                              style: Font.preview.copyWith(
                                color: Palette.ink.resolveFrom(context),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    onPressed: _clear,
                    child: Icon(
                      CupertinoIcons.xmark,
                      size: 16,
                      semanticLabel: strings.done,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    Overlay.of(context).insert(banner!);
    timer = Timer(const Duration(seconds: 4), _clear);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
