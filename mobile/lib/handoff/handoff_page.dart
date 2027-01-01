import 'package:new_bot_mobile/devices/bot_avatar.dart';
import 'package:new_bot_mobile/devices/device.dart';
import 'package:new_bot_mobile/chat/conversation_search.dart';
import 'package:new_bot_mobile/settings/sections.dart';
import 'package:new_bot_mobile/pairing/connect_page.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:new_bot_mobile/pairing/task_detail.dart';
import 'package:new_bot_mobile/chat/reading.dart';
import 'package:new_bot_mobile/chat/materials.dart';
import 'package:new_bot_mobile/runtime/phone_scope.dart';
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/handoff/handoffs.dart';
import 'package:new_bot_mobile/pairing/computer_link.dart';

import 'package:new_bot_mobile/storage/phone_store.dart';
import 'package:new_bot_mobile/theme.dart';
import 'package:new_bot_mobile/ui/beijing_time.dart';
import 'package:new_bot_mobile/ui/dialogs.dart';
import 'package:new_bot_mobile/ui/navigation.dart';

part 'receipt.dart';

void openHandoff(
  BuildContext context,
  Handoffs service,
  String origin,
  String text, {
  bool repeat = false,
  int? anchor,
  bool Function()? sourceValid,
}) {
  Navigator.of(context).push(
    CupertinoPageRoute<void>(
      builder: (_) => _Confirmation(
        service: service,
        origin: origin,
        text: text,
        repeat: repeat,
        anchor: anchor,
        sourceValid: sourceValid,
      ),
    ),
  );
}

class _Confirmation extends StatefulWidget {
  const _Confirmation({
    required this.service,
    required this.origin,
    required this.text,
    required this.repeat,
    required this.anchor,
    required this.sourceValid,
  });
  final Handoffs service;
  final String origin;
  final String text;
  final bool repeat;
  final int? anchor;
  final bool Function()? sourceValid;
  @override
  State<_Confirmation> createState() => _ConfirmationState();
}

class _ConfirmationState extends State<_Confirmation> {
  final operation = operationId();
  late final input = TextEditingController(text: widget.text);
  Target? selected;
  bool sending = false;
  bool picking = false;
  bool failed = false;
  bool get sourceValid => widget.sourceValid?.call() ?? true;

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  final materials = <Excerpt>[];
  final skipped = <int>{};
  String get body => [
    input.text.trim(),
    for (final (index, item) in materials.indexed)
      if (!skipped.contains(index)) item.text,
  ].join('\n\n');

  Future<void> pick(bool photo) async {
    if (sending || picking || materials.length >= 4) return;
    setState(() => picking = true);
    final result = await handoffMaterial(context, photo);
    if (!mounted) return;
    setState(() {
      if (result != null) materials.add(result);
      picking = false;
    });
  }

  Future<void> edit(int index) async {
    final item = materials[index];
    final s = Strings.of(context);
    final choice = await choose(context, [
      s.selectText,
      s.removeItem,
    ], title: item.name);
    if (!mounted || choice == null) return;
    if (choice == s.removeItem) {
      setState(() {
        materials.removeAt(index);
        final updated = [
          for (final number in skipped)
            if (number != index) number > index ? number - 1 : number,
        ];
        skipped
          ..clear()
          ..addAll(updated);
      });
      return;
    }
    final text = await revise(
      context,
      item.name,
      item.text,
      help: item.photo ? s.imageExcerpt : s.textExcerpt,
    );
    if (!mounted || text == null || text.trim().isEmpty) return;
    setState(
      () => materials[index] = (
        name: item.name,
        text: text.trim(),
        bytes: item.bytes,
        photo: item.photo,
      ),
    );
  }

  Future<void> submit(Target target) async {
    if (sending || picking || !sourceValid) return;
    final s = Strings.of(context);
    final approved = body;
    final included = {
      for (final (index, item) in materials.indexed)
        if (!skipped.contains(index)) '${index + 1}. ${item.name}': item.text,
    };
    final service = widget.service;
    final link = service.links
        .where((item) => item.computer?.id == target.pin)
        .firstOrNull;
    if (link == null) return;
    final generation = link.generation;
    bool valid() =>
        mounted &&
        sourceValid &&
        link.generation == generation &&
        service.targets.contains(target);
    setState(() => sending = true);
    FocusScope.of(context).unfocus();
    try {
      if (!await confirm(
            context,
            s.handoffSend,
            [
              target.label,
              if (included.isNotEmpty) included.keys.join('\n'),
              approved,
              s.handoffHelp,
            ].join('\n\n'),
            guard: service,
            valid: valid,
          ) ||
          !valid()) {
        return;
      }
      await service.submit(
        operation,
        widget.origin,
        target,
        approved,
        anchor: widget.anchor,
        selected: included,
      );
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        CupertinoPageRoute<void>(
          builder: (_) => ReceiptPage(service, operation),
        ),
      );
    } on Exception {
      if (mounted) setState(() => failed = true);
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    return CupertinoPageScaffold(
      navigationBar: CupertinoNavigationBar(middle: Text(s.handoff)),
      backgroundColor: Palette.side.resolveFrom(context),
      child: SafeArea(
        child: ListenableBuilder(
          listenable: widget.service,
          builder: (context, _) {
            if (!sourceValid) return Center(child: Caption(s.alertExpired));
            final targets = widget.service.targets;
            final target = selected;
            final available = widget.service.links
                .where(
                  (item) =>
                      item.computer == null && !item.needsUnlock && !item.busy,
                )
                .firstOrNull;
            final locked = sending || picking;
            final valid =
                target != null &&
                targets.contains(target) &&
                input.text.trim().isNotEmpty &&
                body.length <= 2000;
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (widget.repeat) Caption(s.handoffNew),
                Section([
                  if (targets.isEmpty) ...[
                    Entry(
                      s.handoffTarget,
                      subtitle: s.handoffOffline,
                      icon: CupertinoIcons.desktopcomputer,
                    ),
                    if (available != null)
                      Entry(
                        s.connectComputer,
                        icon: CupertinoIcons.plus,
                        open: locked
                            ? null
                            : () => page<Device>(
                                context,
                                ConnectPage(widget.service.links),
                              ),
                      ),
                  ],
                  for (final option in targets)
                    Entry(
                      option.label,
                      leading: BotAvatar(Bot(option.bot, ''), size: 34),
                      trailing: Icon(
                        option == target
                            ? CupertinoIcons.checkmark_circle_fill
                            : CupertinoIcons.circle,
                        color: Palette.accent.resolveFrom(context),
                      ),
                      open: locked
                          ? null
                          : () => setState(() => selected = option),
                    ),
                ], label: s.selectTarget),
                Caption(s.requestTask),
                CupertinoTextField(
                  decoration: fieldSurface(context),
                  controller: input,
                  placeholder: s.handoff,
                  minLines: 3,
                  maxLines: 9,
                  enabled: !locked,
                  onChanged: (_) => setState(() => {}),
                  padding: const EdgeInsets.all(14),
                ),
                const SizedBox(height: 18),
                Section([
                  for (final (index, item) in materials.indexed)
                    Entry(
                      item.name,
                      subtitle:
                          '${(item.bytes / 1024).ceil()} KB · ${item.text}',
                      leading: CupertinoButton(
                        padding: EdgeInsets.zero,
                        onPressed: locked
                            ? null
                            : () => setState(() {
                                if (!skipped.add(index)) skipped.remove(index);
                              }),
                        child: Icon(
                          skipped.contains(index)
                              ? CupertinoIcons.circle
                              : CupertinoIcons.checkmark_circle,
                        ),
                      ),
                      open: locked ? null : () => edit(index),
                    ),
                  if (picking)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: CupertinoActivityIndicator(),
                    )
                  else if (materials.length < 4) ...[
                    Entry(
                      s.selectDocument,
                      icon: CupertinoIcons.doc_text,
                      open: locked ? null : () => pick(false),
                    ),
                    Entry(
                      s.pickPhoto,
                      icon: CupertinoIcons.photo,
                      open: locked ? null : () => pick(true),
                    ),
                  ] else
                    Entry(s.materialLimit),
                ], label: s.selectedMaterials),
                Caption(
                  '${body.length} / 2000 · ${body.length > 2000 ? s.documentLong : s.documentHelp}',
                ),
                if (failed) Caption(s.remoteFailure),
                CupertinoButton.filled(
                  borderRadius: cardRadius,
                  onPressed: !locked && valid ? () => submit(target) : null,
                  child: Text(s.checkTask),
                ),
                const SizedBox(height: 16),
                Caption(s.handoffHelp),
              ],
            );
          },
        ),
      ),
    );
  }
}
