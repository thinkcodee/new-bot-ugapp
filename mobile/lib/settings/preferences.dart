import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:new_bot_mobile/devices/welcome.dart';
import 'package:new_bot_mobile/theme.dart';
import 'package:new_bot_mobile/devices/alert_target.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:new_bot_mobile/chat/reading.dart';
import 'package:new_bot_mobile/devices/bot_avatar.dart';
import 'package:new_bot_mobile/devices/device.dart';
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/runtime/phone_runtime.dart';
import 'package:new_bot_mobile/runtime/phone_scope.dart';
import 'package:new_bot_mobile/settings/sections.dart';
import 'package:new_bot_mobile/ui/dialogs.dart';

Map<String, String> themes(Strings s) => {
  'light': s.light,
  'dark': s.dark,
  'system': s.system,
};
Map<String, String> languages(Strings s) => {
  'system': s.system,
  'zh': s.chinese,
  'en': s.english,
};

void savePreference(BuildContext context, VoidCallback save) {
  try {
    save();
  } on Exception {
    notice(context, Strings.of(context).localError);
  }
}

class General extends StatelessWidget {
  const General({super.key});
  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final local = PhoneScope.of(context)!;
    Widget choice(
      String key,
      String label,
      Map<String, String> options,
      String fallback,
    ) {
      final selected = local.store.option(key);
      return Options(
        options,
        options.containsKey(selected) ? selected! : fallback,
        (option) => savePreference(context, () => local.change(key, option)),
        label: label,
      );
    }

    return DetailPage(s.general, [
      Section([
        Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              Row(
                children: [
                  const BotAvatar(Bot.secretary, size: 30),
                  const SizedBox(width: 6),
                  Expanded(child: Bubble(s.sampleReply, mine: false)),
                ],
              ),
              Bubble(s.sampleAsk, mine: true, bot: Bot.secretary),
            ],
          ),
        ),
      ]),
      choice('theme', s.theme, themes(s), 'system'),
      choice('fontSize', s.fontSize, {
        'small': s.small,
        'normal': s.normal,
        'large': s.large,
        'extraLarge': s.extraLarge,
      }, 'normal'),
      choice('bubble', s.bubbleColor, {
        'mono': s.monochrome,
        'bot': s.botColor,
      }, 'mono'),
      Options(
        languages(s),
        local.store.language ?? 'system',
        (option) => savePreference(
          context,
          () => local.language(option == 'system' ? null : option),
        ),
        label: s.language,
      ),
      Caption(s.timeZone),
    ]);
  }
}

enum Alert {
  question,
  task,
  sound;

  bool enabled(PhoneRuntime local) =>
      switch (local.store.option('alert/$name')) {
        'on' => true,
        'off' => false,
        _ => this != sound,
      };
  void set(PhoneRuntime local, bool value) =>
      local.change('alert/$name', value ? 'on' : 'off');
}

class Alerts extends StatefulWidget {
  const Alerts({super.key});
  @override
  State<Alerts> createState() => _AlertsState();
}

class _AlertsState extends State<Alerts> {
  bool asking = false;
  Future<void> change(PhoneRuntime local, bool enabled) async {
    if (asking) return;
    setState(() => asking = true);
    final allowed = enabled && await systemAlert<bool>('request') == true;
    if (!mounted) return;
    setState(() => asking = false);
    savePreference(context, () {
      local.change('alert/system', allowed ? 'on' : 'off');
      if (!allowed) AlertTarget.clear(local.store);
    });
    if (!allowed) await systemAlert<void>('clear');
    if (mounted && enabled && !allowed) {
      await notice(context, Strings.of(context).alertDenied);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final local = PhoneScope.of(context)!;
    Widget toggle(Alert alert, String label) => Entry(
      label,
      trailing: CupertinoSwitch(
        value: alert.enabled(local),
        onChanged: (value) =>
            savePreference(context, () => alert.set(local, value)),
      ),
    );
    return DetailPage(s.notifications, [
      Section([
        toggle(Alert.question, s.waitingForYou),
        toggle(Alert.task, s.finishAlerts),
        toggle(Alert.sound, s.sound),
      ], label: s.inAppAlerts),
      if (defaultTargetPlatform == TargetPlatform.iOS)
        Caption(s.liveDecisionPrivacy),
      Section([
        Entry(
          s.systemAlerts,
          subtitle: s.alertAccess,
          trailing: CupertinoSwitch(
            value: local.store.option('alert/system') == 'on',
            onChanged: asking ? null : (enabled) => change(local, enabled),
          ),
        ),
      ], label: s.outsideAlerts),
      Caption(s.alertPrivacy),
      Caption(s.alertLater),
      CupertinoButton.filled(
        onPressed: () async {
          final read = await showCupertinoModalPopup<bool>(
            context: context,
            builder: (context) => SafeArea(
              child: Align(
                alignment: Alignment.topCenter,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Palette.surface.resolveFrom(context),
                      borderRadius: cardRadius,
                    ),
                    child: Entry(
                      s.alertPreview,
                      icon: CupertinoIcons.bell,
                      subtitle: '${s.taskEnded} · ${s.guideReview}',
                      open: () => Navigator.pop(context, true),
                    ),
                  ),
                ),
              ),
            ),
          );
          if (context.mounted && read == true) {
            await exampleReport(context, preview: true);
          }
        },
        child: Text(s.alertPreview),
      ),
    ]);
  }
}
