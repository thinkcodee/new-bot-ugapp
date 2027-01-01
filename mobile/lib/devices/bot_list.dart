import 'package:new_bot_mobile/pairing/report_reader.dart';
import 'package:new_bot_mobile/handoff/handoff_page.dart';
import 'package:new_bot_mobile/devices/navigation.dart';
import 'package:new_bot_mobile/settings/settings_page.dart';
import 'package:new_bot_mobile/devices/activity.dart';
import 'package:new_bot_mobile/devices/bot_row.dart';
import 'package:new_bot_mobile/chat/chrome.dart';
import 'package:new_bot_mobile/chat/materials.dart';
import 'package:new_bot_mobile/chat/conversation_search.dart';
import 'package:new_bot_mobile/devices/home_bots.dart';
import 'package:new_bot_mobile/devices/header_menu.dart';
import 'package:new_bot_mobile/devices/groups.dart';
import 'package:new_bot_mobile/settings/services.dart';
import 'package:new_bot_mobile/pairing/workspace.dart';

import 'package:new_bot_mobile/handoff/handoffs.dart';
import 'package:new_bot_mobile/runtime/phone_scope.dart';
import 'package:new_bot_mobile/runtime/phone_settings.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:new_bot_mobile/chat/chat_page.dart';
import 'package:new_bot_mobile/devices/device.dart';
import 'package:new_bot_mobile/devices/device_menu.dart';
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/pairing/computer_link.dart';
import 'package:new_bot_mobile/pairing/connect_page.dart';
import 'package:new_bot_mobile/pairing/shared_bots.dart';
import 'package:new_bot_mobile/theme.dart';
import 'package:new_bot_mobile/ui/navigation.dart';

class BotList extends StatefulWidget {
  const BotList({
    super.key,
    this.computers = const [],
    this.action,
    this.links = const [],
    this.handoffs,
  });

  final List<Device> computers;
  final Widget? action;
  final List<ComputerLink> links;
  final Handoffs? handoffs;

  @override
  State<BotList> createState() => _BotListState();
}

class _BotListState extends State<BotList> {
  late Device phone;
  bool ownsPhone = false;
  bool initialized = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final local = PhoneScope.of(context);
    if (local != null) {
      if (!initialized) {
        previous = local.store.option('device');
        for (final paired in widget.computers) {
          if (paired.id == previous) {
            current = paired;
            previous = null;
          }
        }
        initialized = true;
        inbox.setMethodCallHandler((call) async {
          if (mounted) await incomingMaterial(context, local);
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) incomingMaterial(context, local);
        });
      }
      phone = local.phone;
    } else if (!ownsPhone) {
      phone = Device.phone();
      ownsPhone = true;
    }
  }

  List<Device> get devices => [phone, ...widget.computers];
  late Device current = phone;

  @override
  void didUpdateWidget(BotList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!devices.contains(current)) current = phone;
    for (final device in widget.computers) {
      if (device.id == previous) {
        current = device;
        previous = null;
      }
    }
  }

  Future<void> _connect() async {
    final selected = await Navigator.of(context).push(
      CupertinoPageRoute<Device>(
        builder: (context) => ConnectPage(widget.links),
      ),
    );
    if (mounted && selected != null) _select(selected);
  }

  @override
  void dispose() {
    if (initialized) inbox.setMethodCallHandler(null);
    if (ownsPhone) phone.dispose();
    super.dispose();
  }

  void _openQuestions(Bot bot) => _open(bot, from: phone, questions: true);

  Future<void> _open(Bot bot, {Device? from, bool questions = false}) async {
    final device = from ?? current;
    final thread = device.thread(bot)..open();
    final route = _ChatRoute(
      reduceMotion: MediaQuery.disableAnimationsOf(context),
      builder: (context) => ChatPage(
        showQuestions: questions,
        handoffs: widget.handoffs,
        devices: devices,
        device: device,
        bot: bot,
        action: widget.action,
      ),
    );
    final selected = await Navigator.of(context).push(route);
    if (!mounted) return;
    thread.close();
    if (selected != null) _select(selected);
  }

  String? query;
  final collapsed = <String>{'archive'};
  String? previous;
  void _select(Device device) {
    previous = null;
    PhoneScope.of(context)?.store.setOption('device', device.id);
    setState(() {
      current = device;
      tab = HomeTab.bots;
      query = null;
    });
  }

  HomeTab tab = HomeTab.bots;
  void _changeTab(HomeTab target) {
    FocusScope.of(context).unfocus();
    setState(() {
      tab = target;
      query = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context);
    final local = PhoneScope.of(context);
    final next = widget.links.vacant;
    final canScan = widget.links.canScan;
    final selected = widget.links
        .where((item) => item.computer == current)
        .firstOrNull;
    final ink = Palette.ink.resolveFrom(context);
    final soft = Palette.soft.resolveFrom(context);
    late final bots = current.isLocal ? local?.bots ?? Bot.values : Bot.values;
    final term = query?.trim().toLowerCase() ?? '';
    Future<void> plus(BuildContext button) async {
      final choice = local == null
          ? strings.connectComputer
          : await showAddMenu(
              button,
              handoff: widget.handoffs != null,
              connect: canScan,
            );
      if (!context.mounted) return;
      if (choice == strings.connectComputer && canScan) {
        await _connect();
        return;
      }
      if (local == null) return;
      if (choice == strings.handoff && widget.handoffs != null) {
        openHandoff(context, widget.handoffs!, Bot.chief.id, '');
      } else if (choice == strings.newGroup) {
        _select(phone);
        await nameGroup(context, local);
      } else if (choice == strings.managePins) {
        _select(phone);
        await page<void>(context, ManagePins(local));
      } else if (choice == strings.addService) {
        final next = await page<Device>(
          context,
          Providers(local, links: widget.links),
        );
        if (mounted && next != null) _select(next);
      } else if (choice == strings.createBot) {
        _select(phone);
        collapsed.remove('');
        await page<void>(context, EditBot(runtime: local));
      }
    }

    Widget list() => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 11),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 8),
            child: Row(
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 9),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        children: [
                          Text(
                            strings.appName,
                            style: Font.title.copyWith(fontSize: 22),
                          ),
                          const SizedBox(width: 9),
                          DeviceMenu(
                            devices: devices,
                            current: current,
                            onChanged: _select,
                            activity: local == null
                                ? null
                                : () => _changeTab(HomeTab.activity),
                            connect: canScan ? _connect : null,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: Palette.surface.resolveFrom(context),
                                borderRadius: pillRadius,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(current.icon, size: 15, color: soft),
                                  const SizedBox(width: 4),
                                  Text(
                                    current.viaTailscale
                                        ? strings.tailscaleDevice(
                                            current.label(strings),
                                          )
                                        : current.label(strings),
                                    style: Font.detail.copyWith(color: soft),
                                  ),
                                  const SizedBox(width: 5),
                                  Icon(
                                    CupertinoIcons.chevron_down,
                                    size: 11,
                                    color: soft,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                ?widget.action,
                if (local != null)
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    onPressed: () =>
                        setState(() => query = query == null ? '' : null),
                    child: Icon(
                      query == null
                          ? CupertinoIcons.search
                          : CupertinoIcons.xmark,
                      color: ink,
                      size: 22,
                      semanticLabel: strings.search,
                    ),
                  ),
                if (next case final link? when link.needsUnlock)
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    onPressed: link.busy ? null : link.restore,
                    child: Text(strings.retry),
                  ),
                if (local != null || canScan)
                  Builder(
                    builder: (context) => CupertinoButton(
                      padding: EdgeInsets.zero,
                      onPressed: () => plus(context),
                      child: Icon(
                        CupertinoIcons.plus,
                        color: ink,
                        semanticLabel: local == null
                            ? strings.connectComputer
                            : strings.moreActions,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (next?.needsUnlock == true)
            Text(strings.storage, style: Font.preview),
          if (query != null && !current.isLocal)
            CupertinoSearchTextField(
              autofocus: true,
              placeholder: strings.search,
              onChanged: (value) => setState(() => query = value),
            ),
          Expanded(
            child: query != null && local != null && current.isLocal
                ? ConversationSearch(local, widget.handoffs, _open)
                : selected != null && term.isEmpty
                ? SharedBots(
                    key: ObjectKey(selected.computer),
                    link: selected,
                    devices: devices,
                    onChanged: _select,
                  )
                : local != null && term.isEmpty && current.isLocal
                ? HomeBots(
                    local,
                    _open,
                    collapsed,
                    resume: ResumeReport(widget.links, jobs: widget.handoffs),
                  )
                : ListView(
                    key: PageStorageKey(current.id),
                    padding: const EdgeInsets.only(top: 8),
                    children: [
                      if (selected != null) ...[
                        for (final entry in selected.names.entries)
                          if (selected.can('read'))
                            RowEntry(
                              entry.value,
                              subtitle: selected
                                  .session
                                  ?.threads[entry.key]
                                  ?.messages
                                  .where(
                                    (row) =>
                                        row.text.toLowerCase().contains(term),
                                  )
                                  .firstOrNull
                                  ?.text,
                              open: () => openHistory(
                                context,
                                selected,
                                Bot(entry.key, entry.value),
                                initial: term,
                              ),
                            ),
                      ] else ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(22, 6, 18, 10),
                          child: Text(
                            strings.bots,
                            style: Font.preview.copyWith(
                              color: Palette.soft.resolveFrom(context),
                            ),
                          ),
                        ),
                        for (final bot in bots)
                          BotRow(
                            bot: bot,
                            thread: current.thread(bot),
                            onOpen: () => _open(bot),
                          ),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
    if (local == null) {
      return CupertinoPageScaffold(child: SafeArea(child: list()));
    }
    final pending = widget.computers.fold(
      phone.decisions,
      (sum, device) => sum + device.decisions,
    );
    return ActivityAlerts(
      openQuestions: _openQuestions,
      local: local,
      links: widget.links,
      devices: devices,
      select: _select,
      jobs: widget.handoffs,
      child: CupertinoPageScaffold(
        backgroundColor: Palette.side.resolveFrom(context),
        child: Column(
          children: [
            Expanded(
              child: SafeArea(
                bottom: false,
                child: switch (tab) {
                  HomeTab.bots => list(),
                  HomeTab.activity => Activity(
                    jobs: widget.handoffs,
                    links: widget.links,
                    devices: devices,
                    openQuestions: _openQuestions,
                    openLocal: (bot) => _open(bot, from: phone),
                    select: _select,
                  ),
                  HomeTab.settings => SettingsPage(
                    links: widget.links,
                    current: current,
                    select: _select,
                  ),
                },
              ),
            ),
            Navigation(selected: tab, pending: pending, onChange: _changeTab),
          ],
        ),
      ),
    );
  }
}

class _ChatRoute extends CupertinoPageRoute<Device> {
  _ChatRoute({required this.reduceMotion, required super.builder});
  final bool reduceMotion;

  @override
  bool canTransitionFrom(TransitionRoute<dynamic> previousRoute) =>
      !reduceMotion && super.canTransitionFrom(previousRoute);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (!reduceMotion) {
      return super.buildTransitions(
        context,
        animation,
        secondaryAnimation,
        child,
      );
    }
    return super.buildTransitions(
      context,
      kAlwaysCompleteAnimation,
      kAlwaysDismissedAnimation,
      FadeTransition(opacity: animation, child: child),
    );
  }
}
