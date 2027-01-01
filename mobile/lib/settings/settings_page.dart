import 'package:new_bot_mobile/devices/phone_guide.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:new_bot_mobile/devices/device.dart';
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/pairing/computer_link.dart';
import 'package:new_bot_mobile/runtime/phone_platform.dart';
import 'package:new_bot_mobile/runtime/phone_scope.dart';
import 'package:new_bot_mobile/settings/device_settings.dart';
import 'package:new_bot_mobile/settings/android_update_panel.dart';
import 'package:new_bot_mobile/settings/local_data.dart';
import 'package:new_bot_mobile/settings/preferences.dart';
import 'package:new_bot_mobile/settings/services.dart';
import 'package:new_bot_mobile/pairing/connect_page.dart';
import 'package:new_bot_mobile/runtime/accounts.dart';
import 'package:new_bot_mobile/settings/sections.dart';
import 'package:new_bot_mobile/theme.dart';
import 'package:new_bot_mobile/ui/navigation.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.links,
    required this.current,
    required this.select,
  });
  final List<ComputerLink> links;
  final Device current;
  final ValueChanged<Device> select;
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  String? query;
  final version = PhonePlatform.version();
  static const icon = 'ios/Runner/AppIcon.icon/Assets/AppIcon.png';
  Widget logo(double size) => ClipRRect(
    borderRadius: BorderRadius.circular(size * .22),
    child: Image.asset(
      icon,
      height: size,
      width: size,
      cacheWidth: (size * 3).round(),
    ),
  );
  Future<void> open(Widget child) async {
    FocusScope.of(context).unfocus();
    final device = await page<Device>(context, child);
    if (!mounted) return;
    if (device != null) widget.select(device);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final local = PhoneScope.of(context)!;
    final links = widget.links;
    final alerts = [
      Alert.question,
      Alert.task,
    ].where((item) => item.enabled(local)).length;
    final language = languages(s)[local.store.language ?? 'system'];
    final theme = themes(s)[local.store.option('theme') ?? 'system'];
    final summary = theme == language ? theme : '$theme · $language';
    final online = links
        .where((link) => link.computer?.isOnline == true)
        .length;
    final count = local.recoverable.length;
    final runs = local.store.usage().fold(0, (n, row) => n + row.count);
    final main = local.models.main;
    final filter = query?.trim().toLowerCase() ?? '';
    bool matches(List<String> words) =>
        words.any((word) => word.toLowerCase().contains(filter));
    var shown = 0;
    Widget group(List<(Entry, List<String>)> rows) {
      final entries = [
        for (final (row, words) in rows)
          if (matches([row.title, ?row.hint, ...words])) row,
      ];
      shown += entries.length;
      return entries.isEmpty
          ? const SizedBox.shrink()
          : Section(entries, inset: 48);
    }

    final updates = local.updates;
    final showRelease = matches([
      s.appName,
      s.releaseNotes,
      if (updates != null) ...[
        s.checkForUpdates,
        s.automaticUpdates,
        if (updates.hasUpdate) s.updateAvailable,
      ],
    ]);
    final pages = [
      if (showRelease)
        FutureBuilder(
          future: version,
          builder: (context, state) {
            final number = state.data;
            Widget release() => Section([
              Entry(
                s.appName,
                leading: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: logo(46),
                ),
                subtitle: number,
                hint: updates?.hasUpdate == true
                    ? s.updateAvailable
                    : s.releaseNotes,
                open: () => open(
                  DetailPage(s.releaseNotes, [
                    Center(child: logo(72)),
                    const SizedBox(height: 12),
                    Center(
                      child: Text(
                        [s.appName, ?number].join('  '),
                        style: Font.name,
                      ),
                    ),
                    const SizedBox(height: 24),
                    if (updates != null) AndroidUpdatePanel(updates),
                    Section([
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(s.releaseSummary, style: Font.body),
                      ),
                    ]),
                  ]),
                ),
              ),
            ]);
            if (updates == null) return release();
            return ListenableBuilder(
              listenable: updates,
              builder: (context, child) => release(),
            );
          },
        ),
      group([
        if (isPhoneGuideVisible)
          (
            Entry(
              s.firstTour,
              icon: CupertinoIcons.sparkles,
              hint: completedSteps(local) == 6
                  ? s.guideReward
                  : '${completedSteps(local)} / 6',
              open: () => open(PhoneGuide(links)),
            ),
            [s.firstTrial, s.guideTitle],
          ),
        (
          Entry(
            s.general,
            icon: CupertinoIcons.gear_alt,
            hint: summary,
            open: () => open(const General()),
          ),
          [s.theme, s.language, s.fontSize, s.light, s.dark, s.bubbleColor],
        ),
        (
          Entry(
            s.modelServices,
            icon: CupertinoIcons.cube,
            hint: main.configured ? main.model : s.noModel,
            open: () => open(Models(links)),
          ),
          [
            s.cloudModel,
            s.enableModel,
            s.addService,
            s.mainModel,
            'API Key',
            for (final item in Service.values) serviceName(item, s),
          ],
        ),
        (
          Entry(
            s.notifications,
            icon: CupertinoIcons.bell,
            hint: local.store.option('alert/system') == 'on'
                ? s.enabled
                : [s.inactive, s.someEnabled, s.enabled][alerts],
            open: () => open(const Alerts()),
          ),
          [s.finishAlerts, s.sound, s.waitingForYou],
        ),
      ]),
      group([
        (
          Entry(
            s.devices,
            icon: CupertinoIcons.device_phone_portrait,
            hint: s.onlineCount(online),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (online > 0)
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: Icon(
                      CupertinoIcons.circle_fill,
                      size: 8,
                      color: Palette.online.resolveFrom(context),
                    ),
                  ),
                const SizedBox(width: 7),
                Icon(
                  CupertinoIcons.chevron_right,
                  size: 14,
                  color: Palette.soft.resolveFrom(context),
                ),
              ],
            ),
            open: () => open(DeviceSettings(links, widget.current)),
          ),
          [
            s.access,
            s.connectComputer,
            s.switchDevice,
            s.scan,
            'Mac',
            s.confirmTailscale,
          ],
        ),
        if (links.canScan)
          (
            Entry(
              s.connectComputer,
              icon: CupertinoIcons.qrcode_viewfinder,
              open: () => open(ConnectPage(links)),
            ),
            [s.scan, s.pasteInvite, s.manualInput],
          ),
        (
          Entry(
            s.connectors,
            icon: CupertinoIcons.link,
            hint: s.manageOnMac,
            open: () => open(Connectors(links)),
          ),
          ['MCP'],
        ),
      ]),
      group([
        (
          Entry(
            s.data,
            icon: CupertinoIcons.folder,
            hint: cacheSize,
            open: () => open(const DataSettings()),
          ),
          [
            s.imageCache,
            s.clearCache,
            s.localData,
            s.clearUpgradeCopies,
            s.erasePhone,
          ],
        ),
        (
          Entry(
            s.privacyPolicy,
            icon: CupertinoIcons.lock,
            open: () => open(
              DetailPage(s.privacyPolicy, [
                for (final text in [
                  s.privacyLocal,
                  s.privacyCloud,
                  s.privacyComputer,
                  s.privacyPermissions,
                  if (updates != null) s.privacyAndroidUpdates,
                  s.privacyRetention,
                  s.privacyContact,
                ])
                  Section([
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(text, style: Font.body),
                    ),
                  ]),
              ]),
            ),
          ),
          [s.localData, s.cloudModel],
        ),
        (
          Entry(
            s.recycleBin,
            icon: CupertinoIcons.trash,
            hint: '$count',
            open: () => open(const RecycleBin()),
          ),
          [s.restore],
        ),
        (
          Entry(
            s.usage,
            icon: CupertinoIcons.chart_bar,
            hint: '${s.today} · $runs',
            open: () => open(const Usage()),
          ),
          [s.completedRuns],
        ),
      ]),
      group([
        (
          Entry(
            s.community,
            icon: CupertinoIcons.chat_bubble,
            open: () => open(const Community()),
          ),
          [s.feedback, s.faq],
        ),
      ]),
    ];
    return Column(
      children: [
        PageTitle(
          s.settings,
          trailing: CupertinoButton(
            padding: EdgeInsets.zero,
            onPressed: () => setState(() => query = query == null ? '' : null),
            child: Icon(
              query == null ? CupertinoIcons.search : CupertinoIcons.xmark,
              size: 21,
              color: Palette.soft.resolveFrom(context),
              semanticLabel: query == null ? s.settingsSearch : s.cancel,
            ),
          ),
        ),
        Expanded(
          child: ListView(
            key: const PageStorageKey('settings'),
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            children: [
              if (query != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: CupertinoSearchTextField(
                    autofocus: true,
                    placeholder: s.settingsSearch,
                    onChanged: (value) => setState(() => query = value),
                  ),
                ),
              ...pages,
              if (shown == 0 && !showRelease) Caption(s.noMatch),
            ],
          ),
        ),
      ],
    );
  }
}
