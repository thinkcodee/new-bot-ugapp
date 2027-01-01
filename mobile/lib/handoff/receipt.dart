part of 'handoff_page.dart';

class HandoffCard extends StatelessWidget {
  const HandoffCard({
    super.key,
    required this.service,
    required this.item,
    this.detail = false,
  });
  final bool detail;
  final Handoffs service;
  final Handoff item;

  Future<void> _retry(BuildContext context) async {
    final strings = Strings.of(context);
    final yes = await showCupertinoDialog<bool>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: Text(strings.handoffRetryHelp),
        content: Text([item.target.label, item.text].join('\n')),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(context),
            child: Text(strings.cancel),
          ),
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(context, true),
            child: Text(strings.handoffRetry),
          ),
        ],
      ),
    );
    if (yes == true) await service.retry(item);
  }

  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context);
    final link = service.linkFor(item);
    final otherRoute = _routeHint(service.original(item), item, strings);
    final following = service.follows(item);
    final active = isPending(item) && following;
    final missing = service.missing(item);
    final available = link != null && !link.acting && !service.busy(item);
    final canStop =
        active &&
        available &&
        link.session?.permissions.contains('stopTask') == true;
    return Container(
      decoration: BoxDecoration(
        color: Palette.bubble.resolveFrom(context),
        borderRadius: cardRadius,
      ),
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(item.target.label, style: Font.name),
          Text(item.text, style: Font.body),
          if (!detail)
            CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: () =>
                  page<void>(context, ReceiptPage(service, item.operation)),
              child: Text(strings.showReceipt),
            ),
          if (!following) Text(strings.unfollowed, style: Font.preview),
          if (isPending(item))
            CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: service.busy(item)
                  ? null
                  : () async {
                      if (following &&
                          !await confirm(
                            context,
                            strings.stopFollowing,
                            strings.followNotice,
                          )) {
                        return;
                      }
                      if (context.mounted) service.follow(item, !following);
                    },
              child: Text(
                following ? strings.stopFollowing : strings.resumeFollowing,
              ),
            ),
          if (active) ...[
            if (otherRoute != null) ...[
              if (!detail) Text(otherRoute, style: Font.preview),
            ] else if (link == null)
              Text(strings.handoffOffline, style: Font.preview)
            else if (missing)
              Text(strings.handoffMissing, style: Font.preview)
            else if (item.task == null)
              Text(strings.handoffCheck, style: Font.preview)
            else if (service.failed(item))
              Text(strings.handoffLast, style: Font.preview),
            if (item.requestedStop)
              Text(strings.handoffStop, style: Font.preview),
          ],
          if (item.task case final task?)
            TaskProgress(
              task: task,
              onOpen: link != null && link.can("history")
                  ? () => openTask(
                      context,
                      link,
                      item.target.bot,
                      task.id,
                      jobs: service,
                    )
                  : null,
              onStop: canStop && !missing
                  ? () async {
                      if (await confirmStop(context) && context.mounted) {
                        await service.stop(item);
                      }
                    }
                  : null,
            ),
          if (item.task?.result case final result?)
            if (PhoneScope.of(context) case final local?)
              CupertinoButton(
                onPressed: () async {
                  final selected = await revise(
                    context,
                    strings.quote,
                    result,
                    help: local.recipient(item.origin) ?? strings.noModel,
                    action: strings.useDraft,
                  );
                  if (selected != null) {
                    appendDraft(local, item.origin, selected);
                  }
                },
                child: Text(strings.quote),
              ),
          if (following && missing && item.task == null && available)
            CupertinoButton(
              onPressed: () => _retry(context),
              child: Text(strings.handoffRetry),
            ),
          if (following && !active && service.targets.isNotEmpty)
            CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: () => openHandoff(
                context,
                service,
                item.origin,
                item.text,
                repeat: true,
              ),
              child: Text(strings.handoffAgain),
            ),
        ],
      ),
    );
  }
}

class ReceiptPage extends StatelessWidget {
  const ReceiptPage(this.service, this.operation, {super.key});
  final Handoffs service;
  final String operation;
  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final local = PhoneScope.of(context);
    return CupertinoPageScaffold(
      navigationBar: CupertinoNavigationBar(middle: Text(s.taskReceipt)),
      child: SafeArea(
        child: ListenableBuilder(
          listenable: service,
          builder: (context, _) {
            final item = service.receipt(operation);
            if (item == null) return Center(child: Text(s.contextMissing));
            final source = service.original(item);
            final otherRoute = _routeHint(source, item, s);
            final offline =
                source != null && source.session == null && source.canReconnect;
            final connected = service.linkFor(item) != null;
            final bot = local?.bots
                .where((bot) => bot.id == item.origin)
                .firstOrNull;
            final anchor = item.anchor;
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (isPending(item) && service.follows(item)) ...[
                  if (otherRoute != null)
                    Caption(otherRoute)
                  else if (!connected)
                    Caption(offline ? s.receiptOffline : s.receiptLost)
                  else if (item.task != null)
                    Caption(s.receiptSaved),
                  if (connected || offline)
                    CupertinoButton(
                      onPressed: service.busy(item)
                          ? null
                          : () => service.recheck(item),
                      child: Text(offline ? s.lookupOnly : s.refreshNow),
                    ),
                ],
                HandoffCard(service: service, item: item, detail: true),
                if (service.canDiscard(item))
                  CupertinoButton(
                    onPressed: () async {
                      if (!await confirm(
                            context,
                            s.deleteReceipt,
                            s.deleteReceiptNotice,
                            destructive: true,
                            guard: service,
                            valid: () => service.canDiscard(item),
                          ) ||
                          !context.mounted) {
                        return;
                      }
                      try {
                        service.discard(item);
                        await Navigator.of(context).maybePop();
                      } on Exception {
                        if (context.mounted) {
                          await notice(context, s.localError);
                        }
                      }
                    },
                    child: Text(s.deleteReceipt),
                  ),
                if (local != null &&
                    bot != null &&
                    anchor != null &&
                    service.linked(item))
                  CupertinoButton(
                    onPressed: () => page<bool>(
                      context,
                      MessageContext(
                        local,
                        bot,
                        anchor,
                        service,
                        latest: false,
                      ),
                    ),
                    child: Text(s.originalInput),
                  ),
                if (service.excerpts(operation).isNotEmpty)
                  Section([
                    for (final entry in service.excerpts(operation).entries)
                      Entry(
                        entry.key,
                        subtitle: entry.value,
                        icon: CupertinoIcons.doc_text,
                        open: () =>
                            page<void>(context, Reader(entry.key, entry.value)),
                      ),
                  ], label: s.materials),
                if (service.updated(operation) case final time?)
                  Caption(
                    '${s.receiptTime} · ${beijingTimeFromMilliseconds(time)}',
                  ),
                Caption('#$operation'),
              ],
            );
          },
        ),
      ),
    );
  }
}

String? _routeHint(ComputerLink? link, Handoff item, Strings strings) {
  if (link == null || !link.onOtherRoute(item.target.grant)) return null;
  return link.viaTailscale
      ? strings.receiptLocalOnly
      : strings.receiptTailscale;
}
