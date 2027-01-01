import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/theme.dart';
import 'package:new_bot_mobile/settings/android_update_prompt.dart';
import 'package:new_bot_mobile/runtime/phone_scope.dart';

class NewBot extends StatelessWidget {
  const NewBot({
    super.key,
    required this.home,
    this.language,
    this.delegates = const [],
  });

  final Widget home;
  final String? language;
  final List<LocalizationsDelegate<Object>> delegates;

  @override
  Widget build(BuildContext context) {
    final runtime = PhoneScope.of(context);
    final store = runtime?.store;
    final updates = runtime?.updates;
    final brightness = switch (store?.option('theme')) {
      'dark' => Brightness.dark,
      'light' => Brightness.light,
      _ => null,
    };
    final factor = switch (store?.option('fontSize')) {
      'small' => 0.9,
      'large' => 1.1,
      'extraLarge' => 1.2,
      _ => 1.0,
    };
    return CupertinoApp(
      locale: switch (language) {
        final value? => Locale(value),
        null => null,
      },
      debugShowCheckedModeBanner: false,
      onGenerateTitle: (context) => Strings.of(context).appName,
      supportedLocales: Strings.supportedLocales,
      localizationsDelegates: [
        ...delegates,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        Strings.delegate,
      ],
      builder: (context, child) {
        final media = MediaQuery.of(context);
        return MediaQuery(
          data: media.copyWith(
            platformBrightness: brightness,
            textScaler: factor == 1
                ? null
                : _AppScale(media.textScaler, factor),
          ),
          child: child ?? const SizedBox.shrink(),
        );
      },
      theme: CupertinoThemeData(
        brightness: brightness,
        primaryColor: Palette.accent,
        scaffoldBackgroundColor: Palette.canvas,
      ),
      home: updates == null
          ? home
          : AndroidUpdatePrompt(updates: updates, child: home),
    );
  }
}

class _AppScale extends TextScaler {
  const _AppScale(this.base, this.factor);
  final TextScaler base;
  final double factor;
  @override
  double scale(double fontSize) => base.scale(fontSize) * factor;
  @override
  double get textScaleFactor => scale(16) / 16;
  @override
  bool operator ==(Object other) =>
      other is _AppScale && other.base == base && other.factor == factor;
  @override
  int get hashCode => Object.hash(base, factor);
}
