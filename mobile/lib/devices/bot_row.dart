import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:new_bot_mobile/devices/bot_avatar.dart';
import 'package:new_bot_mobile/devices/device.dart';
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/theme.dart';

class BotRow extends StatelessWidget {
  const BotRow({
    super.key,
    required this.bot,
    required this.thread,
    required this.onOpen,
    this.onManage,
    this.status,
    this.pending = false,
  });
  final Bot bot;
  final Thread thread;
  final VoidCallback? onOpen;
  final VoidCallback? onManage;
  final String? status;
  final bool pending;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: thread,
    builder: (context, child) {
      final s = Strings.of(context);
      final preview = thread.draft.isNotEmpty
          ? s.draftPreview(thread.draft)
          : status;
      final avatar = BotAvatar(bot, size: onManage == null ? 46 : 38);
      return Container(
        constraints: BoxConstraints(minHeight: onManage == null ? 64 : 56),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: pending ? Palette.line.resolveFrom(context) : null,
          borderRadius: cardRadius,
        ),
        child: Row(
          children: [
            if (onManage != null)
              CupertinoButton(
                padding: EdgeInsets.zero,
                onPressed: onManage,
                child: Semantics(label: s.moreActions, child: avatar),
              )
            else
              GestureDetector(onTap: onOpen, child: avatar),
            const SizedBox(width: 9),
            Expanded(
              child: CupertinoButton(
                padding: const EdgeInsets.symmetric(vertical: 8),
                alignment: Alignment.centerLeft,
                onPressed: onOpen,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      bot.label(s),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Font.body.copyWith(
                        fontSize: 17,
                        color: Palette.ink.resolveFrom(context),
                      ),
                    ),
                    if (preview != null)
                      Text(
                        preview,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Font.preview.copyWith(
                          color: Palette.soft.resolveFrom(context),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (thread.unread > 0)
              Unread(thread.unread)
            else if (onManage != null)
              GestureDetector(
                onTap: onOpen,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                  child: Icon(
                    CupertinoIcons.chevron_right,
                    size: 14,
                    color: Palette.soft.resolveFrom(context),
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );
}

class Unread extends StatelessWidget {
  const Unread(this.count, {super.key});
  final int count;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: const BoxDecoration(
      color: Palette.accent,
      borderRadius: pillRadius,
    ),
    child: Text(
      count > 99 ? '99+' : '$count',
      semanticsLabel: Strings.of(context).unread(count),
      style: Font.detail.copyWith(color: CupertinoColors.white),
    ),
  );
}

class PinnedBots extends StatelessWidget {
  const PinnedBots({
    super.key,
    required this.items,
    required this.device,
    required this.open,
    this.manage,
    this.status,
  });
  final List<Bot> items;
  final Device device;
  final ValueChanged<Bot> open;
  final ValueChanged<Bot>? manage;
  final String? Function(Bot)? status;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        final extent = (box.maxWidth * .30).clamp(88.0, 119.0);
        final canSwipe = items.length * extent <= box.maxWidth - 12;
        return Container(
          alignment: Alignment.center,
          padding: const EdgeInsets.only(top: 8, bottom: 17),
          margin: const EdgeInsets.fromLTRB(6, 0, 6, 5),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: Palette.ink.resolveFrom(context).withValues(alpha: .10),
                width: 1 / MediaQuery.devicePixelRatioOf(context),
              ),
            ),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final bot in items)
                  SizedBox(
                    width: extent,
                    child: GestureDetector(
                      onLongPress: manage == null
                          ? null
                          : () => manage?.call(bot),
                      onHorizontalDragEnd: canSwipe && manage != null
                          ? (event) => manage?.call(bot)
                          : null,
                      child: CupertinoButton(
                        onPressed: () => open(bot),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 2,
                          vertical: 6,
                        ),
                        child: ListenableBuilder(
                          listenable: device.thread(bot),
                          builder: (context, child) {
                            final thread = device.thread(bot);
                            final preview = thread.draft.isNotEmpty
                                ? s.draftPreview(thread.draft)
                                : status?.call(bot);
                            return Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Stack(
                                  clipBehavior: Clip.none,
                                  children: [
                                    BotAvatar(bot, size: 72),
                                    if (thread.unread > 0)
                                      Positioned(
                                        right: 0,
                                        bottom: 2,
                                        child: Unread(thread.unread),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 9),
                                Text(
                                  bot.label(s),
                                  style: Font.body.copyWith(
                                    fontSize: 15,
                                    color: Palette.ink.resolveFrom(context),
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                if (preview != null)
                                  Text(
                                    preview,
                                    style: Font.detail.copyWith(
                                      color: Palette.soft.resolveFrom(context),
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                              ],
                            );
                          },
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
