import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:new_bot_mobile/chat/reading.dart';
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/pairing/computer_link.dart';
import 'package:new_bot_mobile/pairing/protocol.dart';
import 'package:new_bot_mobile/settings/sections.dart';
import 'package:new_bot_mobile/ui/dialogs.dart';
import 'package:new_bot_mobile/ui/navigation.dart';

Future<void> showConversation(
  BuildContext context,
  ComputerLink link,
  String bot,
  PanelItem focus,
  bool Function() valid,
) async {
  final s = Strings.of(context);
  final number = int.tryParse(focus.id);
  if (number == null || !valid() || link.acting) return;
  bool allowed() => valid() && link.can('history') && link.can('read');
  try {
    final response = await link.inspect(bot, 'history', before: number + 20);
    if (!context.mounted || !allowed()) return;
    final rows = response.items.reversed.toList();
    final split = rows.indexWhere((item) => item.id == focus.id);
    if (split < 0) return await notice(context, s.contextMissing);
    final center = ValueKey(focus.id);
    Widget message(PanelItem item) => Bubble(
      item.id == focus.id ? focus.body : item.body,
      mine: item.kind == 'user',
      selected: item.id == focus.id,
      bot: link.bot(bot),
      onTap: () async {
        if (!allowed() || link.acting) return;
        try {
          final detail = (await link.inspect(
            bot,
            'message',
            id: item.id,
          )).items.single;
          if (context.mounted && allowed()) {
            await page<void>(
              context,
              Reader('#${item.id}', detail.body, guard: link, valid: allowed),
            );
          }
        } on Object {
          if (context.mounted) await notice(context, s.contextMissing);
        }
      },
    );
    await page<void>(
      context,
      ListenableBuilder(
        listenable: link,
        builder: (context, _) {
          if (!allowed()) {
            return DetailPage(s.contextTitle, [Caption(s.alertExpired)]);
          }
          return CupertinoPageScaffold(
            navigationBar: CupertinoNavigationBar(middle: Text(s.contextTitle)),
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: CustomScrollView(
                  center: center,
                  anchor: split == 0 ? 0 : .23,
                  slivers: [
                    SliverList.list(
                      children: [
                        for (final row in rows.take(split).toList().reversed)
                          message(row),
                      ],
                    ),
                    SliverList.list(
                      key: center,
                      children: [
                        for (final row in rows.skip(split)) message(row),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  } on Object {
    if (context.mounted) await notice(context, s.remoteFailure);
  }
}
