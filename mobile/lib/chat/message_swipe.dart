import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/theme.dart';

class MessageSwipe extends StatefulWidget {
  const MessageSwipe({
    super.key,
    required this.open,
    required this.onOpen,
    required this.remove,
    required this.child,
  });
  final bool open;
  final ValueChanged<bool> onOpen;
  final VoidCallback remove;
  final Widget child;

  @override
  State<MessageSwipe> createState() => _MessageSwipeState();
}

class _MessageSwipeState extends State<MessageSwipe>
    with SingleTickerProviderStateMixin {
  static const width = 80.0;
  late final progress = AnimationController(
    vsync: this,
    value: widget.open ? 1 : 0,
  );
  @override
  void dispose() {
    progress.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(MessageSwipe oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.open != widget.open &&
        (!progress.isAnimating ||
            progress.isForwardOrCompleted != widget.open)) {
      _settle(widget.open);
    }
  }

  void _settle(bool open, [double velocity = 0]) {
    final target = open ? 1.0 : 0.0;
    if (MediaQuery.disableAnimationsOf(context) || progress.value == target) {
      progress.value = target;
      return;
    }
    final speed = (velocity.abs() / width).clamp(2.0, 12.0);
    progress.fling(velocity: open ? speed : -speed);
  }

  void _end(DragEndDetails details) {
    final speed = details.velocity.pixelsPerSecond.dx;
    final open = speed.abs() > 420 ? speed < 0 : progress.value >= .45;
    if (open != widget.open) widget.onOpen(open);
    _settle(open, speed);
  }

  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context);
    return Semantics(
      hint: strings.swipeMessage,
      customSemanticsActions: {
        CustomSemanticsAction(label: strings.removeItem): widget.remove,
      },
      child: TapRegion(
        enabled: widget.open,
        onTapOutside: (_) => widget.onOpen(false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (_) => progress.stop(),
          onHorizontalDragUpdate: (event) =>
              progress.value -= event.delta.dx / width,
          onHorizontalDragEnd: _end,
          onHorizontalDragCancel: () => _settle(widget.open),
          child: ClipRect(
            child: AnimatedBuilder(
              animation: progress,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.open ? () => widget.onOpen(false) : null,
                child: IgnorePointer(
                  ignoring: widget.open,
                  child: widget.child,
                ),
              ),
              builder: (context, child) => Stack(
                alignment: Alignment.centerRight,
                children: [
                  Transform.translate(
                    offset: Offset(-width * progress.value, 0),
                    child: child,
                  ),
                  if (progress.value > 0)
                    Positioned(
                      right: -width * (1 - progress.value),
                      width: width - 8,
                      child: IgnorePointer(
                        ignoring: !widget.open,
                        child: CupertinoButton(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          borderRadius: pillRadius,
                          color: CupertinoColors.systemRed.resolveFrom(context),
                          onPressed: widget.remove,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              strings.removeItem,
                              style: Font.preview.copyWith(
                                color: CupertinoColors.white,
                              ),
                            ),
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
    );
  }
}
