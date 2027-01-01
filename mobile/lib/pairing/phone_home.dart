import 'package:new_bot_mobile/devices/phone_guide.dart';
import 'package:new_bot_mobile/devices/welcome.dart';
import 'package:new_bot_mobile/devices/device.dart';
import 'package:new_bot_mobile/pairing/connect_page.dart';
import 'package:new_bot_mobile/handoff/handoffs.dart';

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:new_bot_mobile/devices/bot_list.dart';
import 'package:new_bot_mobile/pairing/computer_link.dart';
import 'package:new_bot_mobile/pairing/phone_transport.dart';
import 'package:new_bot_mobile/runtime/phone_scope.dart';
import 'package:new_bot_mobile/ui/navigation.dart';

class PhoneHome extends StatefulWidget {
  const PhoneHome({
    super.key,
    required this.transports,
    this.showWelcome = isPhoneGuideVisible,
  });
  final bool showWelcome;
  final List<PhoneTransport> transports;
  @override
  State<PhoneHome> createState() => _PhoneHomeState();
}

class _PhoneHomeState extends State<PhoneHome> {
  Handoffs? handoffs;
  final links = <ComputerLink>[];
  late final AppLifecycleListener lifecycle;
  @override
  void initState() {
    super.initState();
    lifecycle = AppLifecycleListener(
      onPause: () {
        for (final link in links) {
          link.pause();
        }
      },
      onResume: () {
        for (final link in links) {
          link.resume();
        }
      },
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (links.isNotEmpty) return;
    final store = PhoneScope.of(context)?.store;
    for (final transport in widget.transports) {
      final link = ComputerLink(
        transport,
        store: store,
        contains: (pin) => links.any((item) => item.computer?.id == pin),
      );
      links.add(link);
      unawaited(link.restore());
    }
    if (store != null) handoffs = Handoffs(store.handoffs, links);
  }

  @override
  void dispose() {
    lifecycle.dispose();
    handoffs?.dispose();
    for (final link in links) {
      link.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final local = PhoneScope.of(context);
    if (widget.showWelcome &&
        local != null &&
        local.store.option('welcome') == 'new') {
      void finish() => local.change('welcome', 'seen');
      return Welcome(
        finish: finish,
        guide: () async {
          local.change('guide', 'started');
          await page<void>(context, PhoneGuide(links, jobs: handoffs));
          if (mounted) finish();
        },
        pair: !links.canScan
            ? null
            : () async {
                final selected = await page<Device>(
                  context,
                  ConnectPage(links),
                );
                if (!mounted || selected == null) return;
                local.store.setOption('device', selected.id);
                finish();
              },
      );
    }
    return ListenableBuilder(
      listenable: Listenable.merge(links),
      builder: (context, child) => BotList(
        computers: [for (final link in links) ?link.computer],
        links: links,
        handoffs: handoffs,
      ),
    );
  }
}
