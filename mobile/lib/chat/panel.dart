import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:new_bot_mobile/chat/chrome.dart';
import 'package:new_bot_mobile/chat/local_actions.dart';
import 'package:new_bot_mobile/chat/materials.dart';
import 'package:new_bot_mobile/chat/reading.dart';
import 'package:new_bot_mobile/devices/bot_avatar.dart';
import 'package:new_bot_mobile/devices/device.dart';
import 'package:new_bot_mobile/devices/device_menu.dart';
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/handoff/handoff_page.dart';
import 'package:new_bot_mobile/handoff/handoffs.dart';
import 'package:new_bot_mobile/pairing/computer_link.dart';
import 'package:new_bot_mobile/pairing/workspace.dart';
import 'package:new_bot_mobile/runtime/model_page.dart';
import 'package:new_bot_mobile/runtime/phone_runtime.dart';
import 'package:new_bot_mobile/storage/phone_store.dart' show NoteBackup;
import 'package:new_bot_mobile/theme.dart';
import 'package:new_bot_mobile/ui/beijing_time.dart';
import 'package:new_bot_mobile/ui/dialogs.dart';
import 'package:new_bot_mobile/ui/navigation.dart';

void showPanel(
  BuildContext context,
  Bot bot,
  Device device, {
  PhoneRuntime? local,
  ComputerLink? link,
  Handoffs? jobs,
}) {
  FocusScope.of(context).unfocus();
  var tab = 0;
  var flipped = false;
  showCupertinoModalPopup<void>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, change) {
        final strings = Strings.of(context);
        final tabs = [strings.recent, strings.core, strings.library];
        return Container(
          height: MediaQuery.sizeOf(context).height * .88,
          decoration: BoxDecoration(
            color: Palette.canvas.resolveFrom(context),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
          ),
          child: SafeArea(
            top: false,
            child: ListenableBuilder(
              listenable: Listenable.merge([local, link, jobs]),
              builder: (context, child) {
                if (link != null && link.session?.threads[bot.id] == null) {
                  return Center(child: Text(strings.offline));
                }
                final current =
                    local?.bots.singleWhere((row) => row.id == bot.id) ?? bot;
                return Column(
                  children: [
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onVerticalDragUpdate: (event) {
                        if ((event.primaryDelta ?? 0) > 4) {
                          Navigator.maybePop(context);
                        }
                      },
                      child: SizedBox(
                        height: 38,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            Center(
                              child: Container(
                                width: 38,
                                height: 5,
                                decoration: BoxDecoration(
                                  color: Palette.line.resolveFrom(context),
                                  borderRadius: pillRadius,
                                ),
                              ),
                            ),
                            Align(
                              alignment: Alignment.centerRight,
                              child: CupertinoButton(
                                padding: EdgeInsets.zero,
                                onPressed: () => Navigator.pop(context),
                                child: Icon(
                                  CupertinoIcons.xmark_circle_fill,
                                  size: 22,
                                  color: Palette.soft.resolveFrom(context),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        children: [
                          GestureDetector(
                            onTap: () => change(() => flipped = !flipped),
                            child: _Badge(
                              current,
                              device,
                              flipped,
                              local,
                              link,
                            ),
                          ),
                          const SizedBox(height: 16),
                          Row(
                            children: [
                              for (final (index, title) in tabs.indexed)
                                Expanded(
                                  child: CupertinoButton(
                                    padding: EdgeInsets.zero,
                                    onPressed: () => change(() => tab = index),
                                    child: Column(
                                      children: [
                                        Text(
                                          title,
                                          style: Font.name.copyWith(
                                            color:
                                                (tab == index
                                                        ? Palette.ink
                                                        : Palette.soft)
                                                    .resolveFrom(context),
                                          ),
                                        ),
                                        const SizedBox(height: 8),
                                        Container(
                                          height: 3,
                                          width: 22,
                                          color: tab == index
                                              ? Palette.ink.resolveFrom(context)
                                              : null,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          if (local != null)
                            ..._local(context, current, local, jobs, tab),
                          if (link != null)
                            Workspace(link, current, tab, key: ValueKey(tab)),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        );
      },
    ),
  );
}

List<Widget> _local(
  BuildContext context,
  Bot bot,
  PhoneRuntime local,
  Handoffs? jobs,
  int tab,
) {
  final strings = Strings.of(context);
  final profile = local.store.bots.singleWhere((row) => row.id == bot.id);
  final id = bot.id;
  final notes = local.store.notes(id);
  final flows = notes.where((row) => row.kind == 'flow');
  void edit() => editProfile(context, local, bot);
  Widget button(String title, VoidCallback action) => CupertinoButton(
    onPressed: action,
    child: Text(title, style: Font.preview),
  );
  return switch (tab) {
    0 => [
      RowEntry(
        strings.enableModel,
        subtitle: local.recipient(id) ?? strings.noModel,
        icon: CupertinoIcons.sparkles,
        open: () => page<void>(context, ModelPage(local, id)),
      ),
      if (jobs != null)
        for (final job in jobs.forBot(id))
          HandoffCard(service: jobs, item: job),
      for (final message
          in local.phone
              .thread(bot)
              .history
              .reversed
              .where((row) => !row.isUser)
              .take(8))
        RowEntry(
          message.text,
          icon: CupertinoIcons.chat_bubble,
          open: () =>
              page<void>(context, Reader(bot.label(strings), message.text)),
        ),
    ],
    1 => [
      RowEntry(
        strings.personalPhoto,
        icon: CupertinoIcons.photo,
        open: () => customPhoto(context, local, id),
      ),
      RowEntry(
        strings.useSummary,
        subtitle: local.store.option('summary/$id'),
        icon: CupertinoIcons.doc_text,
        open: () async {
          final summary = await revise(
            context,
            strings.useSummary,
            local.store.option('summary/$id') ?? '',
            help: strings.summaryHint,
          );
          if (summary != null) local.change('summary/$id', summary);
        },
      ),
      RowEntry(
        strings.duty,
        subtitle: profile.duty.isEmpty ? strings.editBot : profile.duty,
        open: edit,
        icon: CupertinoIcons.person,
      ),
      RowEntry(
        strings.memory,
        subtitle: profile.memory,
        open: edit,
        icon: CupertinoIcons.lightbulb,
      ),
      RowEntry(
        strings.flows,
        subtitle: '${flows.length}',
        open: () => retain(context, local, id, '', flow: true),
        icon: CupertinoIcons.plus_circle,
      ),
      for (final note in flows)
        RowEntry(note.body, open: () => openNote(context, local, bot, note)),
    ],
    _ => [
      RowEntry(
        strings.pickFile,
        icon: CupertinoIcons.paperclip,
        open: () => importFile(context, local, id),
      ),
      for (final note in notes.where((row) => row.kind != 'flow'))
        RowEntry(
          note.body,
          icon: CupertinoIcons.doc_text,
          subtitle: [
            if (note.kind == 'unfinished') strings.unfinished,
            beijingTimeFromMilliseconds(note.at),
          ].join(' · '),
          open: () => openNote(context, local, bot, note),
        ),
      button(
        strings.exportData,
        () => shareNotes(context, local.store.exportNotes(id)),
      ),
      button(
        strings.importData,
        () => importFile(context, local, id, backup: true),
      ),
    ],
  };
}

class _Badge extends StatelessWidget {
  const _Badge(this.bot, this.device, this.flipped, this.local, this.link);
  final Bot bot;
  final Device device;
  final bool flipped;
  final PhoneRuntime? local;
  final ComputerLink? link;
  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context);
    final thread = device.thread(bot);
    final facts = local != null
        ? [
            '${strings.materials}  ${local!.store.notes(bot.id, kind: 'note').length}',
            '${strings.flows}  ${local!.store.notes(bot.id, kind: 'flow').length}',
          ]
        : [
            strings.deviceWork(
              link?.session?.threads[bot.id]?.tasks
                      .where((task) => task.status == 'running')
                      .length ??
                  0,
              link?.session?.threads[bot.id]?.questions.length ?? 0,
            ),
          ];
    return Center(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 325, minHeight: 160),
        decoration: BoxDecoration(
          color: Palette.surface.resolveFrom(context),
          borderRadius: cardRadius,
          boxShadow: cardShadow,
          border: Border.all(color: Palette.line.resolveFrom(context)),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        child: Column(
          children: [
            Container(
              height: 6,
              width: 42,
              decoration: BoxDecoration(
                color: Palette.line.resolveFrom(context),
                borderRadius: pillRadius,
              ),
            ),
            const SizedBox(height: 10),
            if (flipped) ...[
              Text(strings.workstation, style: Font.name),
              BotAvatar(bot, size: 66),
              Container(
                height: 5,
                width: 144,
                color: Palette.ink.resolveFrom(context),
              ),
              Text(
                thread.draft.isNotEmpty ? strings.draft : device.label(strings),
                style: Font.preview,
              ),
            ] else ...[
              Row(
                children: [
                  BotAvatar(bot, size: 76),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          [
                            bot.label(strings),
                            if (bot.level case final level?) 'Lv.$level',
                          ].join(' · '),
                          style: Font.name.copyWith(fontSize: 20),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          device.label(strings),
                          style: Font.preview,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(facts.join('    '), style: Font.detail),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 11),
              Row(
                children: [
                  Text(strings.appName, style: Font.name),
                  const Spacer(),
                  for (var i = 0; i < 32; i++)
                    Container(
                      height: 18,
                      width: (i * 7 % 5 == 0 ? 3 : 1),
                      margin: const EdgeInsets.only(left: 2),
                      color: Palette.ink.resolveFrom(context),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
