import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/theme.dart';

enum BotAction { pin, archive, remove, edit, move, model }

class Swipe extends StatefulWidget {
  const Swipe({
    super.key,
    required this.isOpen,
    required this.isPinned,
    required this.archived,
    required this.removable,
    required this.toggle,
    required this.perform,
    required this.child,
  });
  final bool isOpen, isPinned, archived, removable;
  final ValueChanged<bool> toggle;
  final ValueChanged<BotAction> perform;
  final Widget child;
  @override
  State<Swipe> createState() => _SwipeState();
}

class _SwipeState extends State<Swipe> {
  double? drag;
  void finish(double speed, double width) {
    final offset = drag ?? 0;
    setState(() => drag = null);
    if (!widget.isOpen && offset >= 54) {
      widget.perform(BotAction.pin);
      return;
    }
    widget.toggle(
      speed < -450 ||
          speed < 450 && offset < -(widget.isOpen ? width - 32 : width * .34),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final pin = widget.isPinned ? s.unpinBot : s.pinBot;
    final pinIcon = widget.isPinned
        ? CupertinoIcons.pin_slash
        : CupertinoIcons.pin;
    final archive = widget.archived ? s.unarchive : s.archive;
    final actions = [
      (pin, pinIcon, CupertinoColors.systemBlue, BotAction.pin),
      (
        archive,
        CupertinoIcons.archivebox,
        CupertinoColors.systemGrey,
        BotAction.archive,
      ),
      if (widget.removable)
        (
          s.deleteBot,
          CupertinoIcons.trash,
          CupertinoColors.systemRed,
          BotAction.remove,
        ),
    ];
    return LayoutBuilder(
      builder: (context, box) {
        final unit = (box.maxWidth * .165).clamp(49.0, 66.0);
        final width = unit * actions.length;
        final offset = drag ?? (widget.isOpen ? -width : 0);
        final duration = drag != null || MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : menuDuration;
        return Semantics(
          hint: s.swipeHelp,
          customSemanticsActions: {
            for (final a in actions)
              CustomSemanticsAction(label: a.$1): () => widget.perform(a.$4),
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: (_) {
              setState(() => drag = widget.isOpen ? -width : 0);
              if (!widget.isOpen) widget.toggle(false);
            },
            onHorizontalDragUpdate: (event) {
              setState(
                () => drag = ((drag ?? 0) + event.delta.dx).clamp(-width, 76.0),
              );
            },
            onHorizontalDragCancel: () => setState(() => drag = null),
            onHorizontalDragEnd: (event) =>
                finish(event.velocity.pixelsPerSecond.dx, width),
            child: ClipRRect(
              borderRadius: cardRadius,
              child: Stack(
                children: [
                  AnimatedContainer(
                    color: Palette.ink
                        .resolveFrom(context)
                        .withValues(alpha: offset < 0 ? 0.055 : 0),
                    padding: EdgeInsets.only(
                      left: offset > 0 ? offset : 0,
                      right: offset < 0 ? -offset : 0,
                    ),
                    curve: menuCurve,
                    duration: duration,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: widget.isOpen ? () => widget.toggle(false) : null,
                      child: IgnorePointer(
                        ignoring: widget.isOpen,
                        child: widget.child,
                      ),
                    ),
                  ),
                  AnimatedPositioned(
                    left: offset > 0 ? offset - 76 : -76,
                    top: 0,
                    bottom: 0,
                    width: 76,
                    duration: duration,
                    curve: menuCurve,
                    child: ExcludeSemantics(
                      child: ColoredBox(
                        color: CupertinoColors.systemBlue.resolveFrom(context),
                        child: Icon(pinIcon, color: CupertinoColors.white),
                      ),
                    ),
                  ),
                  AnimatedPositioned(
                    right: offset < 0 ? -width - offset : -width,
                    top: 0,
                    bottom: 0,
                    width: width,
                    duration: duration,
                    curve: menuCurve,
                    child: ExcludeSemantics(
                      excluding: !widget.isOpen,
                      child: IgnorePointer(
                        ignoring: !widget.isOpen,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final action in actions)
                              Expanded(
                                child: CupertinoButton(
                                  color: action.$3,
                                  borderRadius: BorderRadius.zero,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 2,
                                  ),
                                  onPressed: () => widget.perform(action.$4),
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          action.$2,
                                          color: CupertinoColors.white,
                                          size: 20,
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          action.$1,
                                          style: Font.detail.copyWith(
                                            color: CupertinoColors.white,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
