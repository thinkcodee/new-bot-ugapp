import 'package:new_bot_mobile/chat/reading.dart';
import 'package:new_bot_mobile/chat/conversation_search.dart';
import 'package:new_bot_mobile/devices/alert_target.dart';
import 'package:new_bot_mobile/devices/device.dart';
import 'package:new_bot_mobile/handoff/handoff_page.dart';
import 'package:new_bot_mobile/pairing/decision.dart';
import 'package:new_bot_mobile/pairing/live_decisions.dart';
import 'package:new_bot_mobile/pairing/shared_bots.dart';
import 'package:new_bot_mobile/pairing/task_detail.dart';
import 'package:new_bot_mobile/storage/phone_store.dart';

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/handoff/handoffs.dart';
import 'package:new_bot_mobile/pairing/computer_link.dart';
import 'package:new_bot_mobile/runtime/phone_runtime.dart';
import 'package:new_bot_mobile/runtime/phone_scope.dart';
import 'package:new_bot_mobile/settings/preferences.dart';
import 'package:new_bot_mobile/theme.dart';
import 'package:new_bot_mobile/ui/dialogs.dart';
import 'package:new_bot_mobile/ui/navigation.dart';

part 'activity_alerts.dart';

enum HomeTab { bots, activity, settings }

class Navigation extends StatelessWidget {
  const Navigation({
    super.key,
    required this.selected,
    required this.pending,
    required this.onChange,
  });
  final HomeTab selected;
  final int pending;
  final ValueChanged<HomeTab> onChange;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final updates = PhoneScope.of(context)?.updates;
    final surface = Palette.surface.resolveFrom(context);
    Widget tab(HomeTab value, IconData icon, String title) {
      final active = value == selected;
      final color = (active ? Palette.accent : Palette.soft).resolveFrom(
        context,
      );
      return Expanded(
        child: Semantics(
          selected: active,
          child: CupertinoButton(
            padding: const EdgeInsets.symmetric(vertical: 6),
            onPressed: () => onChange(value),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 58,
                  height: 27,
                  child: Stack(
                    alignment: Alignment.center,
                    clipBehavior: Clip.none,
                    children: [
                      Icon(icon, size: 24, color: color),
                      if (value == HomeTab.settings && updates != null)
                        Positioned(
                          top: 0,
                          left: 42,
                          child: ListenableBuilder(
                            listenable: updates,
                            builder: (context, child) => updates.hasUpdate
                                ? Icon(
                                    CupertinoIcons.circle_fill,
                                    size: 9,
                                    color: Palette.accent.resolveFrom(context),
                                    semanticLabel: s.updateAvailable,
                                  )
                                : const SizedBox.shrink(),
                          ),
                        ),
                      if (pending > 0 && value == HomeTab.activity)
                        Positioned(
                          top: -4,
                          left: 35,
                          child: Container(
                            alignment: Alignment.center,
                            constraints: const BoxConstraints(
                              minWidth: 20,
                              minHeight: 20,
                            ),
                            decoration: BoxDecoration(
                              color: Palette.accent.resolveFrom(context),
                              border: Border.all(width: 2, color: surface),
                              borderRadius: pillRadius,
                            ),
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Text(
                              '$pending',
                              textScaler: TextScaler.noScaling,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: CupertinoColors.white,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    title,
                    style: Font.detail.copyWith(
                      fontSize: 12,
                      color: color,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        color: surface,
        border: Border(
          top: BorderSide(
            color: Palette.line.resolveFrom(context),
            width: 1 / MediaQuery.devicePixelRatioOf(context),
          ),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            tab(HomeTab.bots, CupertinoIcons.person_2, 'Bot'),
            tab(HomeTab.activity, CupertinoIcons.waveform_path_ecg, s.recent),
            tab(HomeTab.settings, CupertinoIcons.gear_alt, s.settings),
          ],
        ),
      ),
    );
  }
}
