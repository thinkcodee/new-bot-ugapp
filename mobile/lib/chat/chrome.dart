import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:new_bot_mobile/devices/bot_avatar.dart';
import 'package:new_bot_mobile/devices/device.dart';
import 'package:new_bot_mobile/devices/device_menu.dart';
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/theme.dart';

typedef ChatActivity = ({String label, bool running, VoidCallback open});

class ChatHeader extends StatelessWidget {
  const ChatHeader(
    this.bot,
    this.device,
    this.devices, {
    super.key,
    this.panel,
    this.isConnecting = false,
    this.activity,
    this.live = false,
    this.action,
  });
  final Bot bot;
  final Device device;
  final List<Device> devices;
  final VoidCallback? panel;
  final bool isConnecting, live;
  final ChatActivity? activity;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context);
    final ink = Palette.ink.resolveFrom(context);
    return ListenableBuilder(
      listenable: device,
      builder: (context, child) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Row(
          children: [
            CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: () => Navigator.pop(context),
              child: Icon(
                CupertinoIcons.chevron_back,
                color: ink,
                semanticLabel: strings.back,
              ),
            ),
            Expanded(child: Center(child: _title(context, strings, ink))),
            if (panel != null)
              CupertinoButton(
                padding: EdgeInsets.zero,
                onPressed: panel,
                child: Icon(
                  CupertinoIcons.sidebar_right,
                  color: ink,
                  semanticLabel: strings.panel,
                ),
              )
            else
              action ?? const SizedBox(width: 44),
          ],
        ),
      ),
    );
  }

  Widget _title(BuildContext context, Strings strings, Color ink) {
    final item = activity;
    if (item == null) {
      return DeviceMenu(
        devices: devices,
        current: device,
        onChanged: (selected) => Navigator.pop(context, selected),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: ChatIdentity(bot, device, connecting: isConnecting),
        ),
      );
    }
    final large = MediaQuery.textScalerOf(context).scale(15) > 17;
    final height = large ? 40.0 : 36.0;
    return Semantics(
      hint: [bot.label(strings), device.label(strings)].join(' · '),
      child: CupertinoButton(
        padding: EdgeInsets.zero,
        minimumSize: const Size(48, 48),
        onPressed: item.open,
        child: Container(
          constraints: BoxConstraints(
            maxWidth: large ? 248 : 214,
            minHeight: height,
          ),
          padding: const EdgeInsets.only(left: 6, right: 15),
          decoration: live
              ? null
              : const BoxDecoration(
                  color: Palette.island,
                  borderRadius: pillRadius,
                ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              BotAvatar(bot, size: 30),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  item.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Font.name.copyWith(
                    fontSize: 15,
                    color: live ? ink : CupertinoColors.white,
                  ),
                ),
              ),
              if (item.running) ...[
                const SizedBox(width: 8),
                CupertinoActivityIndicator(
                  radius: 7,
                  color: Palette.online.resolveFrom(context),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class ChatIdentity extends StatelessWidget {
  const ChatIdentity(
    this.bot,
    this.device, {
    super.key,
    this.expanded = false,
    this.connecting = false,
  });
  final Bot bot;
  final Device device;
  final bool expanded, connecting;

  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context);
    final secondary = expanded
        ? Palette.islandDetail
        : Palette.soft.resolveFrom(context);
    final offline = !device.isLocal && !device.isOnline && !connecting;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        BotAvatar(bot, size: 30),
        const SizedBox(width: 6),
        Flexible(
          flex: expanded ? 4 : 6,
          child: Text(
            bot.label(strings),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: expanded
                ? Font.preview.copyWith(color: CupertinoColors.white)
                : Font.name.copyWith(color: Palette.ink.resolveFrom(context)),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 7),
          child: DecoratedBox(
            decoration: BoxDecoration(color: secondary, shape: BoxShape.circle),
            child: const SizedBox.square(dimension: 2),
          ),
        ),
        Flexible(
          flex: expanded ? 6 : 5,
          child: Text(
            [device.label(strings), if (offline) strings.offline].join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Font.preview.copyWith(color: secondary),
          ),
        ),
        if (!expanded) ...[
          const SizedBox(width: 6),
          Icon(CupertinoIcons.chevron_down, size: 11, color: secondary),
        ],
      ],
    );
  }
}

class RowEntry extends StatelessWidget {
  const RowEntry(
    this.title, {
    super.key,
    this.subtitle,
    this.open,
    this.icon,
    this.trailing,
  });
  final String title;
  final String? subtitle;
  final VoidCallback? open;
  final IconData? icon;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => CupertinoButton(
    padding: EdgeInsets.zero,
    onPressed: open,
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
      decoration: BoxDecoration(
        color: Palette.surface.resolveFrom(context),
        borderRadius: BorderRadius.circular(13),
      ),
      margin: const EdgeInsets.only(bottom: 5),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 20, color: Palette.soft.resolveFrom(context)),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: Font.body.copyWith(
                    color: Palette.ink.resolveFrom(context),
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (subtitle != null && subtitle!.isNotEmpty)
                  Text(
                    subtitle!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Font.detail.copyWith(
                      color: Palette.soft.resolveFrom(context),
                    ),
                  ),
              ],
            ),
          ),
          if (trailing != null)
            trailing!
          else if (open != null)
            Icon(
              CupertinoIcons.chevron_forward,
              color: Palette.soft.resolveFrom(context),
              size: 14,
            ),
        ],
      ),
    ),
  );
}
