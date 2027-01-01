import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:intl/intl.dart';
import 'package:new_bot_mobile/devices/device.dart';
import 'package:new_bot_mobile/devices/header_menu.dart';
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/theme.dart';

class DeviceMenu extends StatelessWidget {
  const DeviceMenu({
    super.key,
    required this.devices,
    required this.current,
    required this.onChanged,
    required this.child,
    this.activity,
    this.connect,
  });

  final List<Device> devices;
  final Device current;
  final ValueChanged<Device> onChanged;
  final Widget child;
  final VoidCallback? activity, connect;

  @override
  Widget build(BuildContext context) => Semantics(
    hint: Strings.of(context).switchDevice,
    child: CupertinoButton(
      padding: EdgeInsets.zero,
      onPressed: () => _choose(context),
      child: child,
    ),
  );

  Future<void> _choose(BuildContext context) async {
    final selected = await showHeaderMenu<Device>(
      context,
      label: Strings.of(context).switchDevice,
      builder: (context) => _DeviceChoices(
        devices: devices,
        current: current,
        activity: activity,
        connect: connect,
      ),
    );
    if (context.mounted && selected != null && selected.id != current.id) {
      onChanged(selected);
    }
  }
}

class _DeviceChoices extends StatelessWidget {
  const _DeviceChoices({
    required this.devices,
    required this.current,
    this.activity,
    this.connect,
  });

  final List<Device> devices;
  final Device current;
  final VoidCallback? activity, connect;

  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context);
    final ink = Palette.ink.resolveFrom(context);
    Widget action(IconData icon, String text, VoidCallback open) => Expanded(
      child: CupertinoButton(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
        onPressed: () {
          Navigator.pop(context);
          open();
        },
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: ink, size: 19),
            const SizedBox(width: 7),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  text,
                  maxLines: 1,
                  style: Font.preview.copyWith(
                    color: ink,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
          child: Text(
            strings.switchDevice,
            style: Font.detail.copyWith(
              color: Palette.soft.resolveFrom(context),
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        for (final device in devices)
          ListenableBuilder(
            listenable: device,
            builder: (context, child) =>
                _DeviceRow(device: device, isSelected: device.id == current.id),
          ),
        if (activity != null || connect != null) ...[
          const MenuDivider(),
          Row(
            children: [
              if (activity case final open?)
                action(CupertinoIcons.waveform_path_ecg, strings.recent, open),
              if (activity != null && connect != null)
                Container(
                  width: 1 / MediaQuery.devicePixelRatioOf(context),
                  height: 18,
                  color: ink.withValues(alpha: .14),
                ),
              if (connect case final open?)
                action(CupertinoIcons.link, strings.connectComputer, open),
            ],
          ),
        ],
      ],
    );
  }
}

class _DeviceRow extends StatelessWidget {
  const _DeviceRow({required this.device, required this.isSelected});
  final Device device;
  final bool isSelected;

  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context);
    final accent = Palette.accent.resolveFrom(context);
    final ink = Palette.ink.resolveFrom(context);
    final status = [
      device.status(strings),
      if (device.running + device.decisions > 0)
        strings.deviceWork(device.running, device.decisions),
      if (device.unread > 0) strings.unread(device.unread),
      if (device.lastSynced case final DateTime synced when !device.isOnline)
        strings.lastSynced(
          DateFormat.Md(strings.localeName)
              .add_Hm()
              .format(synced.add(const Duration(hours: 8))),
        ),
    ];
    return Semantics(
      container: true,
      selected: isSelected,
      child: CupertinoButton(
        onPressed: () => Navigator.pop(context, device),
        color: isSelected ? accent.withValues(alpha: .09) : null,
        borderRadius: cardRadius,
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: (isSelected ? Palette.surface : Palette.bubble)
                    .resolveFrom(context),
                borderRadius: cardRadius,
              ),
              child: Icon(
                device.icon,
                color: isSelected ? accent : ink,
                size: 21,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    device.label(strings),
                    style: Font.name.copyWith(color: ink),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    status.join(' · '),
                    style: Font.detail.copyWith(
                      color: Palette.soft.resolveFrom(context),
                    ),
                  ),
                ],
              ),
            ),
            if (isSelected)
              Icon(
                CupertinoIcons.check_mark_circled_solid,
                color: accent,
                size: 21,
              ),
          ],
        ),
      ),
    );
  }
}

extension DeviceLabel on Device {
  String label(Strings strings) =>
      isLocal ? strings.phone : name ?? strings.mac(id.substring(0, 6));
  String status(Strings strings) {
    if (isLocal) return strings.independent;
    if (!isOnline) return strings.offline;
    return viaTailscale ? strings.tailscaleOnline : strings.online;
  }

  IconData get icon => isLocal
      ? CupertinoIcons.device_phone_portrait
      : CupertinoIcons.device_laptop;
}
