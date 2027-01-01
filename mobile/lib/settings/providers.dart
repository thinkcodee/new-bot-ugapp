import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:new_bot_mobile/devices/device.dart';
import 'package:new_bot_mobile/devices/device_menu.dart';
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/pairing/computer_link.dart';
import 'package:new_bot_mobile/runtime/accounts.dart';
import 'package:new_bot_mobile/runtime/online.dart';
import 'package:new_bot_mobile/runtime/phone_runtime.dart';
import 'package:new_bot_mobile/settings/account_form.dart';
import 'package:new_bot_mobile/settings/device_settings.dart';
import 'package:new_bot_mobile/settings/sections.dart';
import 'package:new_bot_mobile/settings/service_widgets.dart';
import 'package:new_bot_mobile/theme.dart';
import 'package:new_bot_mobile/ui/dialogs.dart';
import 'package:new_bot_mobile/ui/navigation.dart';

class Providers extends StatefulWidget {
  const Providers(this.runtime, {super.key, this.links = const []});
  final List<ComputerLink> links;
  final PhoneRuntime runtime;
  @override
  State<Providers> createState() => _ProvidersState();
}

class _ProvidersState extends State<Providers> {
  String query = '';
  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final local = widget.runtime;
    final services = Service.values
        .where(
          (item) =>
              item != Service.custom &&
              '${serviceName(item, s)} ${item.name}'.toLowerCase().contains(
                query,
              ),
        )
        .toList();
    final computers = computerServices.keys.join(
      Localizations.localeOf(context).languageCode == 'zh' ? '、' : ', ',
    );
    final mac = '$computers ${s.onComputer}'.toLowerCase().contains(query);
    final useCustom =
        '${s.customApi} custom api chat completions responses messages'
            .toLowerCase()
            .contains(query);
    Future<void> add(Service service) async {
      FocusScope.of(context).unfocus();
      final saved = await page<bool>(context, AccountForm(local, service));
      if (context.mounted && saved == true) Navigator.pop(context);
    }

    return DetailPage(s.addService, [
      CupertinoSearchTextField(
        placeholder: s.providerSearch,
        onChanged: (value) =>
            setState(() => query = value.trim().toLowerCase()),
      ),
      const SizedBox(height: 24),
      if (services.isNotEmpty)
        Section([
          LayoutBuilder(
            builder: (context, box) {
              final scale = MediaQuery.textScalerOf(context).scale(13);
              final columns = (box.maxWidth / (scale * 6.55)).floor().clamp(
                2,
                4,
              );
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Wrap(
                  children: [
                    for (final service in services)
                      SizedBox(
                        width: box.maxWidth / columns,
                        child: Builder(
                          builder: (context) {
                            final account = local.models.accounts
                                .where((a) => a.service == service)
                                .firstOrNull;
                            return CupertinoButton(
                              padding: const EdgeInsets.symmetric(
                                vertical: 12,
                                horizontal: 2,
                              ),
                              onPressed: () async {
                                if (account == null) return add(service);
                                await page<void>(
                                  context,
                                  AccountPage(local, account),
                                );
                                if (mounted) setState(() {});
                              },
                              child: Column(
                                children: [
                                  Stack(
                                    clipBehavior: Clip.none,
                                    children: [
                                      ServiceMark(service, size: 31),
                                      if (account != null)
                                        Positioned(
                                          bottom: -5,
                                          right: -8,
                                          child: DecoratedBox(
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              color: Palette.surface
                                                  .resolveFrom(context),
                                            ),
                                            child: Icon(
                                              CupertinoIcons
                                                  .checkmark_circle_fill,
                                              color: Palette.online.resolveFrom(
                                                context,
                                              ),
                                              size: 17,
                                              semanticLabel: s.enabled,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    serviceName(service, s),
                                    style: Font.detail.copyWith(
                                      color: Palette.ink.resolveFrom(context),
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ], label: s.onlineServices),
      if (services.isEmpty && !mac && !useCustom) Caption(s.noMatch),
      if (useCustom || services.isEmpty && !mac)
        Section([
          Entry(
            s.customApi,
            leading: const ServiceMark(Service.custom),
            subtitle: Api.values.map((api) => api.label).join(' / '),
            open: () => add(Service.custom),
          ),
        ]),
      if (mac) ...[
        Section([
          Entry(
            computers,
            icon: CupertinoIcons.desktopcomputer,
            open: () async {
              final device = await page<Device>(
                context,
                _ComputerServices(widget.links, local),
              );
              if (context.mounted && device != null) {
                Navigator.pop(context, device);
              }
            },
          ),
        ], label: s.onComputer),
        Caption(s.computerModels),
      ],
    ]);
  }
}

const computerServices = {
  'Ollama': 11434,
  'LM Studio': 1234,
  'Bionic': 1235,
  'oMLX': 8000,
};

class _ComputerServices extends StatelessWidget {
  const _ComputerServices(this.links, this.local);
  final List<ComputerLink> links;
  final PhoneRuntime local;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge(links),
      builder: (context, child) {
        return DetailPage(s.onComputer, [
          Caption(s.computerModels),
          Section([
            for (final entry in computerServices.entries)
              Entry(
                entry.key,
                icon: CupertinoIcons.desktopcomputer,
                subtitle: 'http://localhost:${entry.value}/v1',
              ),
          ]),
          if (links.isNotEmpty)
            Section([
              for (final link in links)
                if (link.computer case final device?)
                  Entry(
                    device.label(s),
                    icon: device.icon,
                    hint: device.status(s),
                    open: () => Navigator.pop(context, device),
                  ),
              Entry(
                s.connectComputer,
                icon: CupertinoIcons.plus_circle,
                open: () async {
                  final device = await page<Device>(
                    context,
                    DeviceSettings(links, local.phone),
                  );
                  if (context.mounted && device != null) {
                    Navigator.pop(context, device);
                  }
                },
              ),
            ], label: s.remoteBots),
        ]);
      },
    );
  }
}

class AccountPage extends StatefulWidget {
  const AccountPage(this.local, this.account, {super.key});
  final PhoneRuntime local;
  final Account account;
  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  Online? connection;
  bool busy = false;
  @override
  void dispose() {
    connection?.cancel();
    super.dispose();
  }

  Future<void> test(String model) async {
    final s = Strings.of(context);
    final account = widget.account;
    if (!await confirm(
          context,
          s.testAccount,
          '$model\n${account.url}\n\n${s.testHint}',
        ) ||
        !mounted) {
      return;
    }
    setState(() => busy = true);
    try {
      final provider = await account.open(model);
      if (!mounted) return;
      connection = provider;
      await provider.test();
      if (mounted) await notice(context, s.testOk);
    } on Object {
      if (mounted) await notice(context, s.cloudError);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final account = widget.account;
    final s = Strings.of(context);
    final book = widget.local.models;
    final model = book.main.account == account.id
        ? book.main.model
        : account.models.first;
    Future<void> assign(String name) async {
      if (!await confirm(
            context,
            s.setMain,
            '$name\n${account.url}\n\n${s.cloudConsent}',
          ) ||
          !context.mounted) {
        return;
      }
      book.select(null, Choice(account.id, name));
      Navigator.pop(context);
    }

    return DetailPage(s.accountInfo, [
      Section([
        Entry(
          account.name,
          leading: ServiceMark(account.service),
          subtitle: accountSummary(account, s),
        ),
        Entry(s.serviceUrl, subtitle: account.url),
        Entry(s.apiProtocol, hint: account.api.label),
        Entry(
          busy ? s.waitingTest : s.testAccount,
          icon: CupertinoIcons.bolt,
          subtitle: model,
          open: busy ? null : () => test(model),
        ),
      ]),
      Section([
        for (final name in account.models.take(5))
          Entry(
            name,
            trailing: book.main.account == account.id && name == book.main.model
                ? const Icon(CupertinoIcons.check_mark)
                : null,
            open: busy ? null : () => assign(name),
          ),
        if (account.models.length > 5)
          Entry(
            s.modelFilter,
            icon: CupertinoIcons.search,
            open: () async {
              final name = await page<String>(
                context,
                ModelList(account.models),
              );
              if (name != null && context.mounted) await assign(name);
            },
          ),
      ], label: s.setMain),
      CupertinoButton(
        onPressed: busy
            ? null
            : () async {
                final saved = await page<bool>(
                  context,
                  AccountForm(widget.local, account.service, editing: account),
                );
                if (context.mounted && saved == true) Navigator.pop(context);
              },
        child: Text(s.editAccount),
      ),
      CupertinoButton(
        onPressed: busy
            ? null
            : () async {
                if (!await confirm(
                      context,
                      s.removeAccount,
                      s.disconnectHint,
                    ) ||
                    !context.mounted) {
                  return;
                }
                try {
                  await book.disconnect(account);
                  if (context.mounted) {
                    await showKeyRemovalNotice(context, book);
                  }
                  if (context.mounted) Navigator.pop(context);
                } on Object {
                  if (context.mounted) await notice(context, s.localError);
                }
              },
        child: Text(
          s.removeAccount,
          style: const TextStyle(color: CupertinoColors.systemRed),
        ),
      ),
    ]);
  }
}
