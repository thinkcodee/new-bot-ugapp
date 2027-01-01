import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/runtime/android_updates.dart';
import 'package:new_bot_mobile/settings/android_update_prompt.dart';
import 'package:new_bot_mobile/settings/preferences.dart';
import 'package:new_bot_mobile/settings/sections.dart';
import 'package:new_bot_mobile/theme.dart';

class AndroidUpdatePanel extends StatelessWidget {
  const AndroidUpdatePanel(this.updates, {super.key});
  final AndroidUpdates updates;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: updates,
    builder: (context, child) {
      final s = Strings.of(context);
      final status = updates.result;
      final message = switch (status) {
        null || AndroidRelease() => null,
        UpdateStatus.checking => s.checkingUpdates,
        UpdateStatus.current => s.updateCurrent,
        UpdateStatus.older => s.updateOlder,
        UpdateStatus.paused => s.updatePaused,
        UpdateStatus.incompatible => s.updateIncompatible,
        UpdateStatus.timeout => s.updateTimeout,
        UpdateStatus.offline => s.updateOffline,
        UpdateStatus.unavailable => s.updateUnavailable,
        UpdateStatus.invalid => s.updateInvalid,
      };
      return AndroidUpdatePrompt(
        updates: updates,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Section([
              CupertinoButton(
                onPressed: status == UpdateStatus.checking
                    ? null
                    : updates.check,
                child: Text(s.checkForUpdates),
              ),
              if (message != null)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(message, style: Font.body),
                  ),
                ),
              if (status is AndroidRelease) _Available(status),
            ]),
            Section([
              Entry(
                s.automaticUpdates,
                trailing: CupertinoSwitch(
                  value: updates.isAutomatic,
                  onChanged: (value) => savePreference(
                    context,
                    () => updates.setAutomatic(value),
                  ),
                ),
              ),
            ]),
            Caption(s.automaticUpdatesHelp),
            Caption(s.updatePrivacy),
          ],
        ),
      );
    },
  );
}

class _Available extends StatelessWidget {
  const _Available(this.release);
  final AndroidRelease release;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final language = Localizations.localeOf(context).languageCode;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('${s.updateAvailable} · ${release.version}', style: Font.name),
          const SizedBox(height: 8),
          Text(release.notes(language), style: Font.body),
          const SizedBox(height: 12),
          Caption(s.androidInstallHelp),
          CupertinoButton.filled(
            onPressed: () => installAndroidUpdate(context, release),
            child: Text(s.updateNow),
          ),
        ],
      ),
    );
  }
}
