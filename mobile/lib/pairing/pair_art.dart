import 'package:new_bot_mobile/devices/device.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:new_bot_mobile/devices/bot_avatar.dart';
import 'package:new_bot_mobile/theme.dart';

class PairArt extends StatelessWidget {
  const PairArt({super.key});
  @override
  Widget build(BuildContext context) {
    final ink = Palette.ink.resolveFrom(context);
    final surface = Palette.surface.resolveFrom(context);
    final accent = Palette.accent.resolveFrom(context);
    final compact = MediaQuery.sizeOf(context).height < 720;
    return ExcludeSemantics(
      child: Center(
        child: Padding(
          padding: EdgeInsets.only(
            top: compact ? 0 : 16,
            bottom: compact ? 12 : 26,
          ),
          child: SizedBox(
            height: compact ? 94 : 140,
            child: FittedBox(
              child: SizedBox(
                width: 225,
                height: 140,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Container(
                      width: 174,
                      height: 111,
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: .1),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(width: 6, color: ink),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const BotAvatar(Bot.chief, size: 55),
                          const SizedBox(width: 12),
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: surface,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Icon(
                              CupertinoIcons.qrcode,
                              size: 52,
                              color: ink,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Positioned(
                      bottom: 9,
                      child: Container(
                        height: 8,
                        width: 210,
                        decoration: BoxDecoration(
                          color: Palette.soft.resolveFrom(context),
                          borderRadius: pillRadius,
                        ),
                      ),
                    ),
                    Positioned(
                      right: 10,
                      bottom: 5,
                      child: Transform.rotate(
                        angle: .14,
                        child: Container(
                          width: 56,
                          height: 102,
                          decoration: BoxDecoration(
                            color: surface,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(width: 3, color: ink),
                            boxShadow: menuShadow,
                          ),
                          child: Icon(
                            CupertinoIcons.qrcode_viewfinder,
                            size: 41,
                            color: accent,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
