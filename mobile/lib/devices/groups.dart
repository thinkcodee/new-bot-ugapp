import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:new_bot_mobile/devices/bot_avatar.dart';
import 'package:new_bot_mobile/devices/device.dart';
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/runtime/organization.dart';
import 'package:new_bot_mobile/runtime/phone_runtime.dart';
import 'package:new_bot_mobile/settings/preferences.dart';
import 'package:new_bot_mobile/settings/sections.dart';
import 'package:new_bot_mobile/theme.dart';
import 'package:new_bot_mobile/ui/dialogs.dart';

Future<String?> nameGroup(
  BuildContext context,
  PhoneRuntime local, [
  String? id,
]) async {
  final s = Strings.of(context);
  final org = local.organization;
  final name = TextEditingController(text: org.groups[id]);
  try {
    final result = await showCupertinoDialog<String>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: Text(id == null ? s.newGroup : s.rename),
        content: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: CupertinoTextField(
            decoration: fieldSurface(context),
            controller: name,
            maxLength: 40,
            autofocus: true,
            placeholder: s.groupName,
            style: Font.body.copyWith(color: Palette.ink.resolveFrom(context)),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(context),
            child: Text(s.cancel),
          ),
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(context, name.text.trim()),
            child: Text(s.save),
          ),
        ],
      ),
    );
    if (result == null || result.isEmpty || !context.mounted) return null;
    if ([s.archive, s.bots, s.newGroup].contains(result)) {
      throw const FormatException();
    }
    return org.saveGroup(id, result);
  } on FormatException {
    if (context.mounted) await notice(context, s.duplicateGroup);
  } on Exception {
    if (context.mounted) await notice(context, s.localError);
  } finally {
    name.dispose();
  }
  return null;
}

Future<String?> pickGroup(BuildContext context, PhoneRuntime local) async {
  final s = Strings.of(context);
  final groups = {'': s.bots, ...local.organization.groups};
  final value = await choose(context, [
    ...groups.values,
    s.newGroup,
  ], title: s.moveGroup);
  if (!context.mounted || value == null) return null;
  if (value == s.newGroup) return nameGroup(context, local);
  return groups.keys.firstWhere((k) => groups[k] == value);
}

class ManagePins extends StatelessWidget {
  const ManagePins(this.local, {super.key});
  final PhoneRuntime local;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: local,
    builder: (context, child) {
      final s = Strings.of(context);
      final org = local.organization;
      final bots = local.bots;
      final pins = org.pins(bots);
      final others = bots.where(
        (bot) => org.placement(bot.id) == Placement.normal,
      );
      void toggle(Bot bot, Placement target) =>
          savePreference(context, () => org.place(bot.id, target));
      return DetailPage(s.managePins, [
        if (pins.isNotEmpty) ...[
          Caption(s.sortHint),
          Section([
            ReorderableList(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: pins.length,
              onReorderItem: (from, to) {
                final order = pins.map((b) => b.id).toList();
                order.insert(to, order.removeAt(from));
                savePreference(context, () => org.sort(order));
              },
              itemBuilder: (context, index) {
                final bot = pins[index];
                return Container(
                  key: ValueKey(bot.id),
                  decoration: fieldSurface(context),
                  child: Row(
                    children: [
                      CupertinoButton(
                        padding: EdgeInsets.zero,
                        onPressed: () => toggle(bot, Placement.normal),
                        child: Icon(
                          CupertinoIcons.minus_circle_fill,
                          color: CupertinoColors.systemRed,
                          semanticLabel: s.unpinBot,
                        ),
                      ),
                      BotAvatar(bot, size: 38),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          bot.label(s),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Font.body,
                        ),
                      ),
                      ReorderableDragStartListener(
                        index: index,
                        child: SizedBox.square(
                          dimension: 52,
                          child: Icon(
                            CupertinoIcons.line_horizontal_3,
                            color: Palette.soft.resolveFrom(context),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ]),
        ],
        if (others.isNotEmpty)
          Section(
            [
              for (final bot in others)
                Entry(
                  bot.label(s),
                  leading: BotAvatar(bot, size: 38),
                  trailing: const Icon(CupertinoIcons.plus_circle),
                  open: () => toggle(bot, Placement.pin),
                ),
            ],
            label: s.addPin,
            inset: 65,
          ),
      ]);
    },
  );
}
