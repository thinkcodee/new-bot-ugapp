import 'package:new_bot_mobile/devices/phone_guide.dart';
import 'package:new_bot_mobile/settings/sections.dart';
import 'package:new_bot_mobile/storage/phone_store.dart';

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:new_bot_mobile/chat/local_actions.dart';
import 'package:new_bot_mobile/devices/bot_avatar.dart';
import 'package:new_bot_mobile/devices/bot_row.dart';
import 'package:new_bot_mobile/devices/device.dart';
import 'package:new_bot_mobile/devices/groups.dart';
import 'package:new_bot_mobile/devices/swipe.dart';
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/runtime/model_page.dart';
import 'package:new_bot_mobile/runtime/organization.dart';
import 'package:new_bot_mobile/runtime/phone_runtime.dart';
import 'package:new_bot_mobile/runtime/phone_settings.dart';
import 'package:new_bot_mobile/settings/preferences.dart';
import 'package:new_bot_mobile/theme.dart';
import 'package:new_bot_mobile/ui/dialogs.dart';
import 'package:new_bot_mobile/ui/navigation.dart';

class HomeBots extends StatefulWidget {
  const HomeBots(
    this.local,
    this.open,
    this.collapsed, {
    super.key,
    this.resume,
  });
  final Widget? resume;
  final PhoneRuntime local;
  final ValueChanged<Bot> open;
  final Set<String> collapsed;
  @override
  State<HomeBots> createState() => _HomeBotsState();
}

class _HomeBotsState extends State<HomeBots> {
  PhoneRuntime get local => widget.local;
  Organization get org => local.organization;
  String? revealed;
  Timer? timer;
  final scroll = ScrollController();
  ({String label, VoidCallback apply})? undo;

  @override
  void initState() {
    super.initState();
    scroll.addListener(_close);
  }

  void _close() {
    if (revealed != null) setState(() => revealed = null);
  }

  @override
  void dispose() {
    timer?.cancel();
    scroll.dispose();
    super.dispose();
  }

  void _undo(String label, VoidCallback apply) {
    timer?.cancel();
    setState(() => undo = (label: label, apply: apply));
    timer = Timer(const Duration(seconds: 5), () {
      if (mounted) setState(() => undo = null);
    });
  }

  Future<void> _menu(Bot bot) async {
    _close();
    final s = Strings.of(context);
    final state = org.placement(bot.id);
    final actions = {
      state == Placement.pin ? s.unpinBot : s.pinBot: BotAction.pin,
      state == Placement.archive ? s.unarchive : s.archive: BotAction.archive,
      s.profileEdit: BotAction.edit,
      s.enableModel: BotAction.model,
      s.moveGroup: BotAction.move,
      if (bot.id != 'chief') s.deleteBot: BotAction.remove,
    };
    final result = await choose(context, actions.keys, title: bot.label(s));
    if (mounted && result != null) await _perform(bot, actions[result]!);
  }

  Future<void> _perform(Bot bot, BotAction action) async {
    _close();
    final s = Strings.of(context);
    final id = bot.id;
    final state = org.placement(id);
    final order = org.order;
    try {
      switch (action) {
        case BotAction.edit:
          await editProfile(context, local, bot);
        case BotAction.model:
          await page<void>(context, ModelPage(local, id));
        case BotAction.move:
          final key = await pickGroup(context, local);
          if (key == null || !mounted) return;
          org.move(id, key);
          widget.collapsed.remove(key);
        case BotAction.remove:
          if (local.hasIndividualService(id)) {
            await notice(context, s.disconnectBeforeTrash);
            return;
          }
          if (!await confirm(
                context,
                s.trashBot,
                '${bot.label(s)}\n${s.trashHelp}',
                destructive: true,
              ) ||
              !mounted) {
            return;
          }
          if (!local.dismiss(id)) {
            await notice(context, s.trashBusy);
            return;
          }
          _undo(s.trashed, () => local.restore(id));
        case BotAction.pin:
        case BotAction.archive:
          final (next, message) = action == BotAction.pin
              ? state == Placement.pin
                    ? (Placement.normal, s.unpinned)
                    : (Placement.pin, s.pinned)
              : state == Placement.archive
              ? (Placement.normal, s.unarchive)
              : (Placement.archive, s.archived);
          org.place(id, next);
          if (next == Placement.normal) widget.collapsed.remove(org.group(id));
          if (next == Placement.pin && scroll.hasClients) scroll.jumpTo(0);
          _undo(message, () {
            org.place(id, state);
            if (state == Placement.pin) org.sort(order);
          });
      }
    } on Exception {
      if (mounted) await notice(context, s.localError);
    }
  }

  Future<void> _create(String key) async {
    _close();
    if (widget.collapsed.contains(key)) {
      setState(() => widget.collapsed.remove(key));
    }
    await page<void>(context, EditBot(runtime: local, group: key));
  }

  Future<void> _groupMenu(String key, String name) async {
    final s = Strings.of(context);
    final choice = await choose(context, [
      s.createBot,
      s.rename,
      s.deleteGroup,
    ], title: name);
    if (choice == null || !mounted) return;
    if (choice == s.createBot) {
      await _create(key);
    } else if (choice == s.rename) {
      await nameGroup(context, local, key);
    } else if (await confirm(
          context,
          s.deleteGroup,
          s.deleteGroupHelp,
          destructive: true,
        ) &&
        mounted) {
      savePreference(context, () => org.deleteGroup(key));
    }
  }

  Widget _row(Bot bot, bool archived) {
    final id = bot.id;
    return TapRegion(
      key: ValueKey(id),
      onTapOutside: revealed == id ? (_) => _close() : null,
      child: Swipe(
        isPinned: false,
        archived: archived,
        removable: id != 'chief',
        isOpen: revealed == id,
        toggle: (open) => setState(() => revealed = open ? id : null),
        perform: (action) => _perform(bot, action),
        child: GestureDetector(
          onLongPress: () => _menu(bot),
          child: BotRow(
            bot: bot,
            thread: local.phone.thread(bot),
            onOpen: () => widget.open(bot),
            onManage: () => _menu(bot),
            status: local.active == id
                ? Strings.of(context).remoteRunning
                : null,
          ),
        ),
      ),
    );
  }

  Widget _heading(String key, String name, {required bool empty}) {
    final strings = Strings.of(context);
    final folded = widget.collapsed.contains(key);
    final soft = Palette.soft.resolveFrom(context);
    final ink = Palette.ink.resolveFrom(context);
    final label = Text(
      name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Font.preview.copyWith(color: soft),
    );
    return Padding(
      padding: const EdgeInsets.only(left: 9),
      child: Row(
        children: [
          Expanded(
            child: empty
                ? Semantics(container: true, header: true, child: label)
                : CupertinoButton(
                    padding: EdgeInsets.zero,
                    alignment: Alignment.centerLeft,
                    onPressed: () => setState(() {
                      if (!widget.collapsed.remove(key)) {
                        widget.collapsed.add(key);
                      }
                    }),
                    child: Row(
                      children: [
                        Flexible(child: label),
                        const SizedBox(width: 6),
                        Icon(
                          folded
                              ? CupertinoIcons.chevron_right
                              : CupertinoIcons.chevron_down,
                          size: 12,
                          color: soft,
                        ),
                      ],
                    ),
                  ),
          ),
          if (key.isEmpty || empty)
            Semantics(
              container: true,
              child: CupertinoButton(
                padding: const EdgeInsets.symmetric(horizontal: 9),
                onPressed: () => _create(key),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(CupertinoIcons.plus, size: 16, color: ink),
                    const SizedBox(width: 4),
                    Text(
                      strings.createBot,
                      style: Font.preview.copyWith(
                        color: ink,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (key.isNotEmpty && key != 'archive')
            CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: () => _groupMenu(key, name),
              child: Icon(
                CupertinoIcons.ellipsis,
                semanticLabel: '$name · ${strings.moreActions}',
                color: soft,
                size: 17,
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final bots = local.bots;
    final pins = org.pins(bots);
    final notes = local.store.latestNotes([for (final bot in bots) bot.id]);
    final groups = {...org.groups, '': s.bots, 'archive': s.archive};
    final sections = <String, List<Bot>>{};
    for (final bot in bots) {
      final state = org.placement(bot.id);
      if (state == Placement.pin) continue;
      final key = state == Placement.archive ? 'archive' : org.group(bot.id);
      (sections[key] ??= []).add(bot);
    }
    return Stack(
      children: [
        Positioned.fill(
          child: ListView(
            controller: scroll,
            key: const PageStorageKey('phone'),
            padding: EdgeInsets.only(bottom: undo == null ? 16 : 74),
            children: [
              if (pins.isNotEmpty)
                PinnedBots(
                  items: pins,
                  device: local.phone,
                  open: widget.open,
                  manage: _menu,
                ),
              ?widget.resume,
              if (isPhoneGuideVisible) GuideReminder(local),
              for (final entry in groups.entries)
                if (entry.key != 'archive' ||
                    sections.containsKey(entry.key)) ...[
                  _heading(
                    entry.key,
                    entry.value,
                    empty: !sections.containsKey(entry.key),
                  ),
                  if (!widget.collapsed.contains(entry.key))
                    for (final bot in sections[entry.key] ?? const <Bot>[])
                      _row(bot, entry.key == 'archive'),
                  const SizedBox(height: 6),
                ],
              if (notes.isNotEmpty)
                Section([
                  for (final note in notes)
                    Entry(
                      note.text,
                      icon: CupertinoIcons.doc_text,
                      open: () {
                        final bot = bots.firstWhere(
                          (bot) => bot.id == note.bot,
                        );
                        final item = local.store.note(bot.id, note.seq);
                        if (item != null) openNote(context, local, bot, item);
                      },
                    ),
                ], label: s.library),
            ],
          ),
        ),
        if (undo case final action?)
          Positioned(
            left: 12,
            right: 12,
            bottom: 9,
            child: Container(
              decoration: BoxDecoration(
                color: Palette.ink.resolveFrom(context),
                borderRadius: cardRadius,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      action.label,
                      style: Font.preview.copyWith(
                        color: Palette.surface.resolveFrom(context),
                      ),
                    ),
                  ),
                  CupertinoButton(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    onPressed: () {
                      timer?.cancel();
                      setState(() => undo = null);
                      savePreference(context, action.apply);
                    },
                    child: Text(
                      s.undo,
                      style: Font.body.copyWith(
                        color: Palette.surface.resolveFrom(context),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
