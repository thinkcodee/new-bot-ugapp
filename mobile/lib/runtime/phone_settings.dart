import 'package:new_bot_mobile/devices/bot_avatar.dart';
import 'package:new_bot_mobile/devices/device.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/devices/groups.dart';
import 'package:new_bot_mobile/runtime/accounts.dart';
import 'package:new_bot_mobile/runtime/model_page.dart';
import 'package:new_bot_mobile/settings/fields.dart';
import 'package:new_bot_mobile/settings/sections.dart';
import 'package:new_bot_mobile/runtime/phone_runtime.dart';
import 'package:new_bot_mobile/storage/phone_store.dart';
import 'package:new_bot_mobile/theme.dart';
import 'package:new_bot_mobile/ui/navigation.dart';

class EditBot extends StatefulWidget {
  const EditBot({
    super.key,
    required this.runtime,
    this.profile,
    this.initialName = '',
    this.group,
  });
  final PhoneRuntime runtime;
  final Profile? profile;
  final String initialName;
  final String? group;
  @override
  State<EditBot> createState() => _EditBotState();
}

class _EditBotState extends State<EditBot> {
  PhoneRuntime get local => widget.runtime;
  String? get id => widget.profile?.id;
  late final original = local.bots.where((bot) => bot.id == id).firstOrNull;
  late int shape = original?.style ?? (local.bots.length + 2) % botShapes;
  late int? color = original?.color;
  bool clearPhoto = false;
  late String group =
      widget.group ?? (id == null ? '' : local.organization.group(id!));
  ({Choice? choice})? model;
  late final name = TextEditingController(text: widget.initialName);
  late final duty = TextEditingController(text: widget.profile?.duty);
  late final address = TextEditingController(
    text: local.store.option('address'),
  );
  late final memory = TextEditingController(text: widget.profile?.memory);
  bool failed = false;

  @override
  void dispose() {
    name.dispose();
    duty.dispose();
    address.dispose();
    memory.dispose();
    super.dispose();
  }

  void _save() {
    try {
      local.saveBot(
        id,
        name.text.trim(),
        duty.text.trim(),
        memory.text.trim(),
        address: id == 'chief' ? address.text.trim() : null,
        style: shape,
        group: group,
        color: color,
        clearPhoto: clearPhoto,
        model: model,
      );
      Navigator.pop(context);
    } on Exception {
      setState(() => failed = true);
    }
  }

  Future<void> _appearance() async {
    final look = await page<Bot>(
      context,
      _Appearance(Bot(id ?? 'sample', '', shape, null, null, color)),
    );
    if (!mounted || look == null) return;
    setState(() {
      shape = look.style;
      color = look.color;
      clearPhoto = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final book = local.models;
    final choice = model != null
        ? model?.choice
        : id == null
        ? null
        : book.choice(id);
    final direct = id == null ? null : book.legacy(id!);
    final preview = Bot(
      id ?? 'sample',
      '',
      shape,
      clearPhoto ? null : original?.photo,
      null,
      color,
    );
    return DetailPage(
      id == null ? s.createBot : s.editBot,
      [
        Center(
          child: CupertinoButton(
            padding: EdgeInsets.zero,
            onPressed: _appearance,
            child: Column(
              children: [
                BotAvatar(preview, size: 78),
                const SizedBox(height: 4),
                Text(
                  s.chooseLook,
                  style: Font.preview.copyWith(
                    color: Palette.accent.resolveFrom(context),
                  ),
                ),
                const SizedBox(height: 15),
              ],
            ),
          ),
        ),
        Section([
          Field(s.botName, name, placeholder: s.botNameHint, limit: 40),
          if (id == 'chief')
            Field(s.callMe, address, placeholder: s.callMeHint, limit: 40),
          Field(s.duty, duty, placeholder: s.dutyHint, lines: 8, limit: 1200),
          Field(
            s.memory,
            memory,
            placeholder: s.memoryHint,
            lines: 8,
            limit: 1200,
          ),
        ]),
        Section([
          Entry(
            s.group,
            icon: CupertinoIcons.folder,
            hint: local.organization.groups[group] ?? s.bots,
            open: () async {
              final key = await pickGroup(context, local);
              if (key != null && mounted) setState(() => group = key);
            },
          ),
          Entry(
            s.enableModel,
            icon: CupertinoIcons.sparkles,
            hint:
                direct ??
                (choice == null
                    ? s.followMain
                    : choice.configured
                    ? choice.model
                    : s.noModel),
            open: () async {
              await page<void>(
                context,
                ModelPage(
                  local,
                  id,
                  draft: choice,
                  onPick: direct != null
                      ? null
                      : (next) => model = (choice: next),
                ),
              );
              if (mounted) setState(() {});
            },
          ),
        ]),
        if (id == null) Caption(s.guideRoles),
        if (id == null)
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              for (final entry in {
                s.meetingTemplate: s.todos,
                s.writingTemplate: s.rewrite,
                s.assistantTemplate: s.summary,
              }.entries)
                CupertinoButton(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  onPressed: () {
                    name.text = entry.key;
                    duty.text = entry.value;
                  },
                  child: Text(entry.key, style: Font.preview),
                ),
            ],
          ),
        if (failed) Caption(s.localError),
      ],
      trailing: ListenableBuilder(
        listenable: name,
        builder: (context, child) => CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: name.text.trim().isEmpty ? null : _save,
          child: Text(s.save),
        ),
      ),
    );
  }
}

class _Appearance extends StatefulWidget {
  const _Appearance(this.bot);
  final Bot bot;
  @override
  State<_Appearance> createState() => _AppearanceState();
}

class _AppearanceState extends State<_Appearance> {
  late int shape = widget.bot.style;
  late int? color = widget.bot.color;
  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    Bot sample(int style) => Bot(widget.bot.id, '', style, null, null, color);
    final selected = sample(shape);
    return DetailPage(
      s.chooseLook,
      [
        Center(child: BotAvatar(selected, size: 104)),
        const SizedBox(height: 20),
        if (selected.id != 'chief')
          Section([
            Padding(
              padding: const EdgeInsets.all(12),
              child: GridView.count(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                padding: EdgeInsets.zero,
                crossAxisCount: MediaQuery.sizeOf(context).width >= 408 ? 6 : 4,
                mainAxisSpacing: 8,
                crossAxisSpacing: 6,
                children: [
                  for (var index = 0; index < botShapes; index++)
                    CupertinoButton(
                      padding: EdgeInsets.zero,
                      onPressed: () => setState(() => shape = index),
                      child: Semantics(
                        label: '${s.shape} ${index + 1}',
                        selected: index == shape,
                        child: Container(
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            borderRadius: cardRadius,
                            border: Border.all(
                              width: 2,
                              color: shape == index
                                  ? Palette.accent.resolveFrom(context)
                                  : CupertinoColors.transparent,
                            ),
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: BotAvatar(sample(index), size: 51),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ], label: s.shape),
        Section([
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 7),
            child: GridView.count(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              padding: EdgeInsets.zero,
              crossAxisCount: 5,
              mainAxisExtent: 51,
              children: [
                for (final (index, tint) in botColors.indexed)
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    onPressed: () => setState(() => color = tint.toARGB32()),
                    child: Semantics(
                      label: '${s.color} ${index + 1}',
                      selected:
                          tint ==
                          selected.tint(CupertinoTheme.brightnessOf(context)),
                      child: Container(
                        width: 31,
                        height: 31,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: tint,
                        ),
                        child:
                            tint ==
                                selected.tint(
                                  CupertinoTheme.brightnessOf(context),
                                )
                            ? const Icon(
                                CupertinoIcons.check_mark,
                                color: CupertinoColors.white,
                                size: 17,
                              )
                            : null,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ], label: s.color),
      ],
      trailing: CupertinoButton(
        padding: EdgeInsets.zero,
        onPressed: () => Navigator.pop(context, selected),
        child: Text(s.done),
      ),
    );
  }
}
