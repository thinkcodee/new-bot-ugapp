import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/theme.dart';

Future<T?> showHeaderMenu<T extends Object>(
  BuildContext context, {
  required String label,
  required WidgetBuilder builder,
  Alignment alignment = Alignment.topCenter,
  double maxWidth = 460,
}) async {
  final anchor = context.findRenderObject();
  if (anchor is! RenderBox) return null;
  final top = anchor.localToGlobal(anchor.size.bottomLeft(Offset.zero)).dy + 6;
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: Strings.of(context).back,
    barrierColor: overlayColor,
    transitionDuration: menuDuration,
    pageBuilder: (context, animation, secondary) {
      final padding = MediaQuery.paddingOf(context);
      final available = MediaQuery.sizeOf(context).height - padding.vertical;
      final menu = Container(
        constraints: BoxConstraints(maxWidth: maxWidth),
        decoration: BoxDecoration(
          color: Palette.surface.resolveFrom(context),
          borderRadius: pillRadius,
          boxShadow: menuShadow,
        ),
        child: Semantics(
          namesRoute: true,
          label: label,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(8),
            child: builder(context),
          ),
        ),
      );
      return SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Padding(
          padding: EdgeInsets.only(
            top: math
                .min(top - padding.top, available / 2)
                .clamp(0.0, available),
          ),
          child: Align(
            alignment: alignment,
            child: MediaQuery.disableAnimationsOf(context)
                ? menu
                : ScaleTransition(
                    alignment: alignment,
                    scale: Tween(
                      begin: .97,
                      end: 1.0,
                    ).animate(animation.drive(CurveTween(curve: menuCurve))),
                    child: menu,
                  ),
          ),
        ),
      );
    },
  );
}

class MenuDivider extends StatelessWidget {
  const MenuDivider({super.key});
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
    height: 1 / MediaQuery.devicePixelRatioOf(context),
    color: Palette.ink.resolveFrom(context).withValues(alpha: .12),
  );
}

Future<String?> showAddMenu(
  BuildContext context, {
  required bool handoff,
  required bool connect,
}) {
  final strings = Strings.of(context);
  return showHeaderMenu<String>(
    context,
    label: strings.moreActions,
    alignment: Alignment.topRight,
    maxWidth: 272,
    builder: (context) {
      final ink = Palette.ink.resolveFrom(context);
      Widget item(IconData icon, String label) => CupertinoButton(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        onPressed: () => Navigator.pop(context, label),
        child: Row(
          children: [
            Icon(icon, size: 20, color: ink),
            const SizedBox(width: 14),
            Expanded(
              child: Text(label, style: Font.body.copyWith(color: ink)),
            ),
          ],
        ),
      );
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          item(CupertinoIcons.person_badge_plus, strings.createBot),
          item(CupertinoIcons.folder_badge_plus, strings.newGroup),
          const MenuDivider(),
          if (handoff) item(CupertinoIcons.desktopcomputer, strings.handoff),
          item(CupertinoIcons.pin, strings.managePins),
          const MenuDivider(),
          item(CupertinoIcons.layers, strings.addService),
          if (connect) item(CupertinoIcons.link, strings.connectComputer),
        ],
      );
    },
  );
}
