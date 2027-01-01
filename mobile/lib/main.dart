import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:new_bot_mobile/app.dart';
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/pairing/phone_home.dart';
import 'package:new_bot_mobile/runtime/phone_platform.dart';
import 'package:new_bot_mobile/runtime/phone_runtime.dart';
import 'package:new_bot_mobile/runtime/phone_scope.dart';
import 'package:new_bot_mobile/storage/phone_store.dart';

void main() => runApp(const _Phone());

class _Phone extends StatefulWidget {
  const _Phone();
  @override
  State<_Phone> createState() => _PhoneState();
}

class _PhoneState extends State<_Phone> {
  late Future<PhoneRuntime> opening = _open();
  PhoneRuntime? runtime;
  late final AppLifecycleListener lifecycle;

  Future<PhoneRuntime> _open() async {
    final store = await PhonePlatform.open();
    try {
      final local = PhoneRuntime(store);
      if (!mounted) {
        local.dispose();
        throw StateError('Phone closed');
      }
      runtime = local;
      unawaited(local.updates?.resume());
      return local;
    } catch (_) {
      store.close();
      rethrow;
    }
  }

  Future<PhoneRuntime> _restart(PhoneRuntime previous) async {
    // Dispose the old routes, event subscriptions and computer links first.
    await WidgetsBinding.instance.endOfFrame;
    previous.dispose();
    previous.store.close();
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    return _open();
  }

  @override
  void initState() {
    super.initState();
    lifecycle = AppLifecycleListener(
      onPause: () => runtime?.stop(),
      onResume: () {
        runtime?.purgeExpired();
        unawaited(runtime?.updates?.resume());
      },
    );
  }

  @override
  void dispose() {
    lifecycle.dispose();
    runtime?.dispose();
    runtime?.store.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    key: ObjectKey(opening),
    future: opening,
    builder: (context, snapshot) {
      if (snapshot.data case final local?) {
        return PhoneScope(
          runtime: local,
          erase: () {
            if (runtime != local) return;
            local.store.requestErase();
            runtime = null;
            setState(() {
              opening = _restart(local);
            });
          },
          child: ListenableBuilder(
            listenable: local,
            child: PhoneHome(transports: PhonePlatform.transports),
            builder: (context, child) => NewBot(
              language: local.store.language,
              home: child ?? const SizedBox.shrink(),
            ),
          ),
        );
      }
      return NewBot(
        home: CupertinoPageScaffold(
          child: SafeArea(
            child: Center(
              child: Builder(
                builder: (context) {
                  final strings = Strings.of(context);
                  if (!snapshot.hasError) {
                    return const SizedBox.shrink();
                  }
                  return ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.all(24),
                    children: [
                      Text(switch (snapshot.error) {
                        NewerDatabase() => strings.updatePhone,
                        EraseFailed() => strings.eraseFailed,
                        _ => strings.openFailed,
                      }),
                      CupertinoButton(
                        onPressed: () => setState(() {
                          opening = _open();
                        }),
                        child: Text(strings.tryAgain),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      );
    },
  );
}
