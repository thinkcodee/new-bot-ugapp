import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/runtime/android_updates.dart';
import 'package:new_bot_mobile/runtime/phone_platform.dart';
import 'package:new_bot_mobile/settings/preferences.dart';

class AndroidUpdatePrompt extends StatefulWidget {
  const AndroidUpdatePrompt({
    super.key,
    required this.updates,
    required this.child,
  });
  final AndroidUpdates updates;
  final Widget child;

  @override
  State<AndroidUpdatePrompt> createState() => _AndroidUpdatePromptState();
}

class _AndroidUpdatePromptState extends State<AndroidUpdatePrompt> {
  late final AppLifecycleListener lifecycle;
  bool showing = false;

  @override
  void initState() {
    super.initState();
    lifecycle = AppLifecycleListener(onResume: showPending);
  }

  @override
  void dispose() {
    lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.updates,
    builder: (context, _) {
      if (ModalRoute.isCurrentOf(context) == true && widget.updates.hasUpdate) {
        WidgetsBinding.instance.addPostFrameCallback((_) => showPending());
      }
      return widget.child;
    },
  );

  Future<void> showPending() async {
    if (!mounted ||
        showing ||
        ModalRoute.of(context)?.isCurrent != true ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    final release = widget.updates.takePrompt();
    if (release == null) return;
    showing = true;
    try {
      final choice = await showCupertinoDialog<Object>(
        context: context,
        builder: (context) {
          final s = Strings.of(context);
          return CupertinoAlertDialog(
            title: Text('${s.updateAvailable} · ${release.version}'),
            content: Text(
              '${release.notes(Localizations.localeOf(context).languageCode)}\n\n${s.androidInstallHelp}',
            ),
            actions: [
              CupertinoDialogAction(
                onPressed: () => Navigator.pop(context, false),
                child: Text(s.updateLater),
              ),
              CupertinoDialogAction(
                isDefaultAction: true,
                onPressed: () => Navigator.pop(context, release),
                child: Text(s.updateNow),
              ),
            ],
          );
        },
      );
      if (!mounted || widget.updates.result != release) return;
      if (choice == release) {
        await installAndroidUpdate(context, release);
      } else if (choice == false) {
        savePreference(context, () => widget.updates.defer(release));
      }
    } finally {
      showing = false;
    }
  }
}

Future<void> installAndroidUpdate(
  BuildContext context,
  AndroidRelease release,
) => showCupertinoDialog<void>(
  context: context,
  builder: (_) => _Installation(release),
);

class _Installation extends StatefulWidget {
  const _Installation(this.release);
  final AndroidRelease release;

  @override
  State<_Installation> createState() => _InstallationState();
}

class _InstallationState extends State<_Installation> {
  int progress = 0;
  String? failure;

  @override
  void initState() {
    super.initState();
    unawaited(download());
  }

  Future<void> download() async {
    try {
      await widget.release.install((percent) {
        if (mounted) setState(() => progress = percent);
      });
    } on Exception catch (error) {
      final code = error is PlatformException ? error.code : 'updateInstaller';
      if (code != 'updateCancelled') {
        if (mounted) setState(() => failure = code);
        return;
      }
    }
    if (mounted) Navigator.pop(context);
  }

  Future<void> openPage() async {
    try {
      await PhonePlatform.openAndroidDownload();
      if (mounted) Navigator.pop(context);
    } on Exception {
      if (mounted) setState(() => failure = 'browser');
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final error = failure;
    final message = switch (error) {
      null =>
        progress < 100 ? s.updateDownloading(progress) : s.updateVerifying,
      'updatePermission' => s.updatePermission,
      'updateInvalid' => s.updateValidationFailed,
      'updateDownload' => s.updateDownloadFailed,
      'browser' => s.androidBrowserFailed,
      _ => s.updateInstallerFailed,
    };
    return PopScope(
      canPop: error != null,
      child: CupertinoAlertDialog(
        title: Text('${s.appName} ${widget.release.version}'),
        content: Text(message),
        actions: [
          if (error == null && progress < 100)
            CupertinoDialogAction(
              onPressed: PhonePlatform.cancelAndroidUpdate,
              child: Text(s.cancel),
            ),
          if (error != null) ...[
            CupertinoDialogAction(
              onPressed: () => Navigator.pop(context),
              child: Text(s.cancel),
            ),
            if (error != 'updateInvalid' && error != 'browser') ...[
              CupertinoDialogAction(
                onPressed: openPage,
                child: Text(s.openAndroidDownload),
              ),
              CupertinoDialogAction(
                isDefaultAction: true,
                onPressed: () {
                  setState(() {
                    progress = 0;
                    failure = null;
                  });
                  unawaited(download());
                },
                child: Text(s.tryAgain),
              ),
            ],
          ],
        ],
      ),
    );
  }
}
