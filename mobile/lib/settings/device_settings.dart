import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:new_bot_mobile/devices/device.dart';
import 'package:new_bot_mobile/devices/device_menu.dart';
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/pairing/computer_link.dart';
import 'package:new_bot_mobile/pairing/connect_page.dart';
import 'package:new_bot_mobile/pairing/shared_bots.dart';
import 'package:new_bot_mobile/pairing/protocol.dart';
import 'package:new_bot_mobile/runtime/phone_scope.dart';
import 'package:new_bot_mobile/settings/sections.dart';
import 'package:new_bot_mobile/ui/navigation.dart';

class DeviceSettings extends StatelessWidget {
  const DeviceSettings(this.links, this.current, {super.key});
  final List<ComputerLink> links;
  final Device current;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final phone = PhoneScope.of(context)!.phone;
    return ListenableBuilder(
      listenable: Listenable.merge(links),
      builder: (context, _) {
        final vacant = links.vacant;
        final devices = [phone, for (final link in links) ?link.computer];
        final selected = devices.contains(current) ? current : phone;
        return DetailPage(s.devices, [
          Section([
            DeviceMenu(
              current: selected,
              devices: devices,
              onChanged: (device) => Navigator.pop(context, device),
              child: Entry(
                selected.label(s),
                icon: selected.icon,
                subtitle: selected.status(s),
                trailing: const Icon(CupertinoIcons.chevron_down, size: 15),
              ),
            ),
          ], label: s.switchDevice),
          ...paired(context, links),
          if (vacant == null && links.isNotEmpty)
            Caption(s.pairLimit)
          else if (vacant?.needsUnlock == true) ...[
            Caption(s.storage),
            CupertinoButton(
              onPressed: vacant!.busy ? null : vacant.restore,
              child: Text(s.tryAgain),
            ),
          ],
          if (links.canScan)
            CupertinoButton.filled(
              onPressed: links.every((item) => item.busy)
                  ? null
                  : () async {
                      final device = await page<Device>(
                        context,
                        ConnectPage(links),
                      );
                      if (context.mounted && device != null) {
                        Navigator.pop(context, device);
                      }
                    },
              child: Text(s.connectComputer),
            ),
          const SizedBox(height: 16),
          Caption(s.pairHelp),
        ]);
      },
    );
  }
}

class Connectors extends StatelessWidget {
  const Connectors(this.links, {super.key});
  final List<ComputerLink> links;
  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge(links),
      builder: (context, _) => DetailPage(s.connectors, [
        Caption(s.connectorHelp),
        ...paired(context, links),
      ]),
    );
  }
}

List<Widget> paired(BuildContext context, List<ComputerLink> links) {
  final s = Strings.of(context);
  final rows = [
    for (final link in links)
      if (link.computer case final device?)
        Entry(
          device.label(s),
          icon: device.icon,
          subtitle: device.status(s),
          hint: s.access,
          open: () => page<void>(context, _Access(link, device)),
        ),
  ];
  return [
    if (rows.isEmpty)
      Caption(s.noConnections)
    else
      Section(rows, inset: 48, label: s.connectedComputers),
  ];
}

class _Access extends StatelessWidget {
  const _Access(this.link, this.device);
  final ComputerLink link;
  final Device device;
  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final actions = {
      'read': s.readChat,
      'send': s.sendChat,
      'execute': s.execution,
      'stopReply': s.stopReply,
      'stopTask': s.stopTask,
      'decide': s.decide,
      'handoff': s.handoff,
      'history': s.readHistory,
      'core': s.core,
      'materials': s.materials,
      'amend': s.amend,
      'routines': s.routines,
      'reports': s.report,
      'web': s.webSearch,
      'team': s.team,
    };
    return ListenableBuilder(
      listenable: link,
      builder: (context, _) {
        if (link.computer != device) {
          return DetailPage(s.devices, [Caption(s.pairChanged)]);
        }
        final permissions = link.session?.permissions ?? {};
        return DetailPage(device.label(s), [
          Section([
            Entry(
              s.rename,
              icon: CupertinoIcons.pencil,
              open: () => renameComputer(context, link),
            ),
          ]),
          if (link.hasTailscale) ...[
            Section([
              Entry(
                s.connectionPath,
                icon: CupertinoIcons.link,
                hint: device.isOnline && !link.viaTailscale
                    ? s.lanOnline
                    : device.status(s),
              ),
              if (link.canReconnect)
                Entry(
                  link.viaTailscale ? s.preferLan : s.tryTailscale,
                  icon: CupertinoIcons.arrow_swap,
                  open: link.busy || link.acting
                      ? null
                      : () => link.reconnect(tailscale: !link.viaTailscale),
                ),
            ]),
            if (!link.needsTailscaleCheck) Caption(s.tailscaleHelp),
          ] else if (link.tailscaleRevoked)
            Caption(s.tailscaleRevoked),
          if (link.needsTailscaleCheck)
            ConnectionStatus(link)
          else if (link.problem case final problem?) ...[
            Caption(
              link.hasTailscale && problem == Problem.offline
                  ? s.tailscaleDelayed
                  : problem.label(s),
            ),
            if (link.canReconnect)
              CupertinoButton(
                onPressed: link.busy ? null : link.reconnect,
                child: Text(s.retry),
              ),
          ] else if (!device.isOnline)
            Caption(s.connecting)
          else ...[
            if (link.names.isNotEmpty)
              Section([
                for (final name in link.names.values) Entry(name),
              ], label: s.remoteBots)
            else
              Caption(s.noNames),
            if (permissions.isEmpty)
              Caption(link.session == null ? s.oldMac : s.noAccess)
            else
              Section(
                [
                  for (final action in actions.entries)
                    if (permissions.contains(action.key))
                      Entry(
                        action.value,
                        icon: CupertinoIcons.check_mark_circled,
                      ),
                ],
                label: s.access,
                inset: 48,
              ),
            Caption(s.connectorHelp),
          ],
          CupertinoButton(
            onPressed: link.busy
                ? null
                : () async {
                    await forgetComputer(context, link);
                    if (context.mounted && link.computer == null) {
                      Navigator.pop(context);
                    }
                  },
            child: Text(
              s.forget,
              style: TextStyle(
                color: CupertinoColors.destructiveRed.resolveFrom(context),
              ),
            ),
          ),
        ]);
      },
    );
  }
}
