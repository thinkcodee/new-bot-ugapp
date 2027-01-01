import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:new_bot_mobile/devices/bot_avatar.dart';
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/runtime/accounts.dart';
import 'package:new_bot_mobile/runtime/phone_runtime.dart';
import 'package:new_bot_mobile/settings/sections.dart';
import 'package:new_bot_mobile/settings/providers.dart';
import 'package:new_bot_mobile/settings/service_widgets.dart';
import 'package:new_bot_mobile/theme.dart';
import 'package:new_bot_mobile/ui/dialogs.dart';
import 'package:new_bot_mobile/ui/navigation.dart';

class ModelPage extends StatelessWidget {
  const ModelPage(this.runtime, this.id, {super.key, this.draft, this.onPick});
  final Choice? draft;
  final ValueChanged<Choice?>? onPick;
  final PhoneRuntime runtime;
  final String? id;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: runtime,
    builder: (context, child) {
      final s = Strings.of(context);
      final book = runtime.models;
      final bot = id;
      final main = bot == null && onPick == null;
      final selected = main
          ? book.main
          : onPick == null
          ? book.choice(bot)
          : draft;
      final direct = bot == null ? null : book.legacy(bot);
      Future<void> pick(Choice? choice) async {
        final target = choice ?? book.main;
        if (target.configured &&
            !await confirm(
              context,
              main ? s.setMain : s.enableModel,
              '${target.model}\n${book.account(target).url}\n\n${s.cloudConsent}',
            )) {
          return;
        }
        if (!context.mounted) return;
        try {
          if (onPick case final save?) {
            save(choice);
          } else {
            book.select(bot, choice);
          }
          Navigator.pop(context);
        } on Exception {
          await notice(context, s.localError);
        }
      }

      Widget option(String title, Choice? value, {String? detail}) {
        final active =
            selected?.account == value?.account &&
            selected?.model == value?.model;
        return Entry(
          title,
          subtitle: detail,
          trailing: Icon(
            active ? CupertinoIcons.check_mark : CupertinoIcons.circle,
            color: (active ? Palette.accent : Palette.line).resolveFrom(
              context,
            ),
            size: 20,
          ),
          open: () => pick(value),
        );
      }

      return DetailPage(main ? s.mainModel : s.enableModel, [
        if (bot != null)
          Caption(
            runtime.bots.where((b) => b.id == bot).firstOrNull?.label(s) ??
                s.phone,
          ),
        if (direct != null && bot != null) ...[
          Section([
            Entry(
              s.oldLink,
              subtitle: direct,
              hint: '${runtime.store.option("tokens/$bot") ?? 0} tokens',
            ),
            Entry(
              s.revokeModel,
              icon: CupertinoIcons.link,
              open: () async {
                if (!await confirm(context, s.revokeModel, s.disconnectHint) ||
                    !context.mounted) {
                  return;
                }
                try {
                  await book.removeLegacy(bot);
                  if (context.mounted) {
                    await showKeyRemovalNotice(context, book);
                  }
                } on Object {
                  if (context.mounted) await notice(context, s.localError);
                }
              },
            ),
          ]),
          Caption(s.oldHint),
        ] else ...[
          if (!main || selected != null && selected.configured)
            Section([
              if (!main)
                option(
                  s.followMain,
                  null,
                  detail: book.main.configured ? book.main.model : s.noModel,
                ),
              if (selected != null && selected.configured)
                option(s.pauseModel, const Choice.unset()),
            ]),
          for (final account in book.accounts)
            Section([
              for (final name in account.models.take(5))
                option(name, Choice(account.id, name)),
              if (account.models.length > 5)
                Entry(
                  s.modelFilter,
                  icon: CupertinoIcons.search,
                  open: () async {
                    final model = await page<String>(
                      context,
                      ModelList(account.models),
                    );
                    if (context.mounted && model != null) {
                      await pick(Choice(account.id, model));
                    }
                  },
                ),
            ], label: account.name),
          Section([
            Entry(
              s.addService,
              icon: CupertinoIcons.add_circled,
              open: () => page<void>(context, Providers(runtime)),
            ),
          ]),
        ],
      ]);
    },
  );
}
