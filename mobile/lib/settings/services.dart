import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:new_bot_mobile/devices/bot_avatar.dart';
import 'package:new_bot_mobile/devices/device.dart';
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/pairing/computer_link.dart';
import 'package:new_bot_mobile/runtime/accounts.dart';
import 'package:new_bot_mobile/runtime/model_page.dart';
import 'package:new_bot_mobile/runtime/phone_scope.dart';
import 'package:new_bot_mobile/settings/account_form.dart';
import 'package:new_bot_mobile/settings/providers.dart';
import 'package:new_bot_mobile/settings/sections.dart';
import 'package:new_bot_mobile/settings/service_widgets.dart';
import 'package:new_bot_mobile/theme.dart';
import 'package:new_bot_mobile/ui/navigation.dart';

export 'package:new_bot_mobile/settings/providers.dart' show Providers;
export 'package:new_bot_mobile/settings/service_widgets.dart' show serviceName;

class Models extends StatelessWidget {
  const Models(this.links, {super.key});
  final List<ComputerLink> links;
  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final local = PhoneScope.of(context)!;
    final book = local.models;
    final custom = local.bots
        .where(
          (bot) => book.legacy(bot.id) != null || book.choice(bot.id) != null,
        )
        .length;
    Future<void> add() async {
      final device = await page<Device>(
        context,
        Providers(local, links: links),
      );
      if (context.mounted && device != null) Navigator.pop(context, device);
    }

    return DetailPage(
      s.modelServices,
      [
        if (book.hasRetiredKeys) ...[
          Caption(s.keyRemovalPending),
          Section([
            Entry(
              s.retryKeyRemoval,
              open: () async {
                await book.retryKeyRemoval();
                if (context.mounted) await showKeyRemovalNotice(context, book);
              },
            ),
          ]),
        ],
        Section(
          [
            Entry(
              s.mainModel,
              icon: CupertinoIcons.cube,
              hint: book.main.configured ? book.main.model : s.noModel,
              open: () => page<void>(context, ModelPage(local, null)),
            ),
            Entry(
              s.perBot,
              hint: custom == 0 ? s.followMain : s.customChoices(custom),
              icon: CupertinoIcons.person_2,
              open: () => page<void>(context, const _BotChoices()),
            ),
            Entry(
              s.webSearch,
              icon: CupertinoIcons.search,
              hint: book.search ? 'DeepSeek' : s.inactive,
              open: () => page<void>(context, const _SearchSettings()),
            ),
          ],
          label: s.useModels,
          inset: 48,
        ),
        Section(
          [
            for (final account in book.accounts)
              Entry(
                account.name,
                leading: ServiceMark(account.service),
                subtitle: accountSummary(account, s),
                open: () => page<void>(context, AccountPage(local, account)),
              ),
            Entry(
              s.addService,
              leading: Icon(
                CupertinoIcons.plus_circle,
                color: Palette.accent.resolveFrom(context),
              ),
              open: add,
            ),
          ],
          label: s.accountList,
          inset: 53,
        ),
        Caption(s.modelExplain),
      ],
      trailing: CupertinoButton(
        padding: EdgeInsets.zero,
        onPressed: add,
        child: Icon(CupertinoIcons.plus, semanticLabel: s.addService),
      ),
    );
  }
}

class _BotChoices extends StatelessWidget {
  const _BotChoices();
  @override
  Widget build(BuildContext context) {
    final local = PhoneScope.of(context)!;
    final s = Strings.of(context);
    String description(String id) {
      final choice = local.models.choice(id);
      return local.models.legacy(id) ??
          (choice == null
              ? s.followMain
              : choice.configured
              ? choice.model
              : s.noModel);
    }

    return DetailPage(s.perBot, [
      Section(
        [
          for (final bot in local.bots)
            Entry(
              bot.label(s),
              leading: BotAvatar(bot, size: 40),
              subtitle: description(bot.id),
              open: () => page<void>(context, ModelPage(local, bot.id)),
            ),
        ],
        label: s.modelPerBot,
        inset: 64,
      ),
      Caption(s.modelExplain),
    ]);
  }
}

class _SearchSettings extends StatelessWidget {
  const _SearchSettings();
  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final local = PhoneScope.of(context)!;
    final book = local.models;
    return DetailPage(s.webSearch, [
      Section([
        Entry(
          'DeepSeek',
          leading: const ServiceMark(Service.deepseek),
          trailing: book.deepseek == null
              ? null
              : CupertinoSwitch(value: book.search, onChanged: book.setSearch),
          hint: book.deepseek == null ? s.addAccount : null,
          open: book.deepseek == null
              ? () => page<bool>(context, AccountForm(local, Service.deepseek))
              : null,
        ),
      ]),
      Caption(s.searchServiceHint),
    ]);
  }
}
