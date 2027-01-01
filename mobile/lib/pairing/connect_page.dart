import 'package:flutter/services.dart';
import 'package:new_bot_mobile/settings/fields.dart';
import 'package:new_bot_mobile/settings/sections.dart';
import 'package:new_bot_mobile/pairing/pair_art.dart';
import 'package:flutter/foundation.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/pairing/computer_link.dart';
import 'package:new_bot_mobile/pairing/protocol.dart';
import 'package:new_bot_mobile/theme.dart';

extension ProblemLabel on Problem {
  String label(Strings strings) => switch (this) {
    Problem.invalid => strings.invalidInvite,
    Problem.upgrade => strings.upgrade,
    Problem.revoked => strings.revoked,
    Problem.denied => strings.denied,
    Problem.expired => strings.expired,
    Problem.busy => strings.busy,
    Problem.offline => strings.unavailable,
    Problem.identity => strings.identity,
    Problem.duplicate => strings.duplicate,
    Problem.camera => strings.camera,
    Problem.cameraBusy => strings.cameraBusy,
    Problem.permission => strings.permission,
    Problem.storage => strings.storage,
  };
}

class ConnectionStatus extends StatelessWidget {
  const ConnectionStatus(this.link, {super.key});
  final ComputerLink link;

  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context);
    final problem = link.problem;
    final message = switch (problem) {
      Problem.identity when link.verifyingTailscale =>
        strings.verifyingTailscale,
      Problem.identity when link.needsTailscaleCheck =>
        link.failedOnTailscale
            ? strings.tailscaleIdentityFailed
            : strings.localIdentityFailed,
      Problem.offline when link.hasTailscale => strings.tailscaleDelayed,
      Problem.offline => strings.connectionDelayed,
      null when link.computer?.isOnline == true => strings.botUnavailable,
      null => strings.connecting,
      _ => problem.label(strings),
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(message, textAlign: TextAlign.center, style: Font.body),
        if (link.needsTailscaleCheck)
          CupertinoButton(
            onPressed: link.verifyingTailscale
                ? link.cancelVerification
                : link.busy || link.acting
                ? null
                : link.reverifyTailscale,
            child: Text(
              link.verifyingTailscale
                  ? strings.cancel
                  : strings.reverifyTailscale,
              textAlign: TextAlign.center,
            ),
          )
        else if (problem != null && link.canReconnect)
          CupertinoButton(
            onPressed: link.busy ? null : link.reconnect,
            child: Text(strings.retry),
          ),
      ],
    );
  }
}

extension InvitationSlots on List<ComputerLink> {
  ComputerLink? get vacant =>
      where((link) => link.computer == null).firstOrNull;
  bool get canScan => any((link) => !link.needsUnlock);
}

class ConnectPage extends StatefulWidget {
  const ConnectPage(this.links, {super.key});
  final List<ComputerLink> links;
  @override
  State<ConnectPage> createState() => _ConnectPageState();
}

class _ConnectPageState extends State<ConnectPage> {
  final input = TextEditingController();
  Invitation? invitation;
  Problem? problem;

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  void _check(String text) {
    FocusScope.of(context).unfocus();
    try {
      final value = Invitation.parse(text);
      setState(() {
        invitation = value;
        problem = null;
      });
    } on FormatException {
      setState(() => problem = Problem.invalid);
    }
  }

  bool scanning = false;
  Future<void> _paste() async {
    String? text;
    try {
      text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    } on PlatformException {
      text = null;
    }
    if (!mounted) return;
    if (text == null || text.trim().isEmpty) {
      await _manual(emptyClipboard: true);
      return;
    }
    _check(text);
    if (problem == Problem.invalid) await _manual(invalid: true);
  }

  Future<void> _manual({
    bool emptyClipboard = false,
    bool invalid = false,
  }) async {
    final s = Strings.of(context);
    setState(() => problem = null);
    final result = await showCupertinoModalPopup<Invitation>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) {
          void check() {
            try {
              Navigator.pop(context, Invitation.parse(input.text));
            } on FormatException {
              update(() {
                invalid = true;
                emptyClipboard = false;
              });
            }
          }

          return Padding(
            padding: MediaQuery.viewInsetsOf(context),
            child: Container(
              decoration: BoxDecoration(
                color: Palette.side.resolveFrom(context),
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(24),
                ),
              ),
              child: SafeArea(
                top: false,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(s.manualInput, style: Font.name),
                          ),
                          CupertinoButton(
                            padding: EdgeInsets.zero,
                            onPressed: () => Navigator.pop(context),
                            child: Text(s.cancel),
                          ),
                        ],
                      ),
                      Section([
                        Field(
                          s.inviteContent,
                          input,
                          placeholder: s.manual,
                          lines: 5,
                          limit: 128,
                          focus: true,
                          onChange: (_) => update(() {
                            invalid = false;
                            emptyClipboard = false;
                          }),
                          trailing: CupertinoButton(
                            padding: EdgeInsets.zero,
                            onPressed: () async {
                              try {
                                final value = await Clipboard.getData(
                                  Clipboard.kTextPlain,
                                );
                                if (!context.mounted) return;
                                final text = value?.text?.trim() ?? '';
                                update(() {
                                  emptyClipboard = text.isEmpty;
                                  invalid = text.length > 128;
                                  if (!emptyClipboard && !invalid) {
                                    input.text = text;
                                  }
                                });
                              } on PlatformException {
                                if (context.mounted) {
                                  update(() => emptyClipboard = true);
                                }
                              }
                            },
                            child: Text(s.paste, style: Font.preview),
                          ),
                        ),
                      ]),
                      if (invalid || emptyClipboard)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Text(
                            invalid ? s.invalidInvite : s.invitePasteFailed,
                            style: Font.preview.copyWith(
                              color: CupertinoColors.systemRed.resolveFrom(
                                context,
                              ),
                            ),
                          ),
                        ),
                      Caption(s.pairText),
                      CupertinoButton.filled(
                        onPressed: input.text.trim().isEmpty ? null : check,
                        child: Text(s.checkInvite),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
    if (mounted && result != null) setState(() => invitation = result);
  }

  Future<void> _scan() async {
    final strings = Strings.of(context);
    setState(() {
      scanning = true;
      problem = null;
    });
    try {
      final text = await widget.links.first.scan((
        prompt: strings.pairIntro,
        cancel: strings.cancel,
      ));
      if (mounted && text != null) _check(text);
    } on Problem catch (error) {
      if (mounted) setState(() => problem = error);
    } finally {
      if (mounted) setState(() => scanning = false);
    }
  }

  Future<void> _confirm(ComputerLink link, Invitation invite) async {
    final failure = await link.pair(invite);
    if (!mounted) return;
    if (failure == null && link.computer != null) {
      Navigator.pop(context, link.computer);
      return;
    }
    setState(() {
      problem = failure;
      invitation = null;
      input.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge(widget.links),
      builder: (context, child) {
        final remote = invitation?.isTailscale == true;
        final link = remote
            ? widget.links
                  .where((item) => item.computer?.id == invitation?.pin)
                  .firstOrNull
            : widget.links.vacant;
        final code = link?.code;
        return PopScope(
          canPop: code == null,
          child: CupertinoPageScaffold(
            backgroundColor: Palette.side.resolveFrom(context),
            navigationBar: CupertinoNavigationBar(
              automaticallyImplyLeading: false,
              middle: Text(strings.connectComputer),
              leading: CupertinoButton(
                padding: EdgeInsets.zero,
                onPressed: code == null || link?.canCancel == true
                    ? () async {
                        await link?.cancelPair();
                        if (context.mounted) Navigator.pop(context);
                      }
                    : null,
                child: Text(strings.cancel),
              ),
            ),
            child: SafeArea(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                children: [
                  if (code != null) ...[
                    const SizedBox(height: 30),
                    Text(strings.waitForMac, style: Font.body),
                    const SizedBox(height: 22),
                    Section([
                      Padding(
                        padding: const EdgeInsets.all(22),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            code,
                            style: Font.title.copyWith(letterSpacing: 8),
                          ),
                        ),
                      ),
                    ]),
                  ] else if (invitation case final invite?) ...[
                    const PairArt(),
                    Caption(remote ? strings.checkTailscale : strings.checkMac),
                    Section([
                      Entry(
                        remote
                            ? strings.tailscaleAddress
                            : strings.computerAddress,
                        icon: CupertinoIcons.desktopcomputer,
                        hint: invite.host,
                      ),
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Caption(strings.fingerprint),
                            Text(
                              invite.pin,
                              style: Font.preview.copyWith(
                                fontFamily: 'monospace',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ]),
                    if (link == null)
                      Caption(
                        remote ? strings.tailscaleNeedsPair : strings.pairLimit,
                      )
                    else
                      CupertinoButton.filled(
                        onPressed: link.busy
                            ? null
                            : () => _confirm(link, invite),
                        child: Text(
                          remote
                              ? strings.confirmTailscale
                              : strings.confirmPair,
                        ),
                      ),
                    CupertinoButton(
                      onPressed: link?.busy == true
                          ? null
                          : () => setState(() {
                              invitation = null;
                              input.clear();
                            }),
                      child: Text(strings.back),
                    ),
                  ] else ...[
                    const PairArt(),
                    Text(
                      strings.pairIntro,
                      textAlign: TextAlign.center,
                      style: Font.name.copyWith(fontSize: 20),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 11, 8, 24),
                      child: Text(
                        strings.pairHelp,
                        textAlign: TextAlign.center,
                        style: Font.preview.copyWith(
                          height: 1.65,
                          color: Palette.soft.resolveFrom(context),
                        ),
                      ),
                    ),
                    if (problem case final issue?)
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          issue.label(strings),
                          textAlign: TextAlign.center,
                          style: Font.preview.copyWith(
                            color: CupertinoColors.systemRed.resolveFrom(
                              context,
                            ),
                          ),
                        ),
                      )
                    else if (defaultTargetPlatform == TargetPlatform.android)
                      Caption(strings.scanPrivacy),
                    CupertinoButton.filled(
                      onPressed: scanning ? null : _scan,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(CupertinoIcons.qrcode_viewfinder),
                          const SizedBox(width: 8),
                          Flexible(child: Text(strings.scan)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                    Section(
                      [
                        Entry(
                          strings.pasteInvite,
                          icon: CupertinoIcons.doc_on_clipboard,
                          open: _paste,
                        ),
                        Entry(
                          strings.manualInput,
                          icon: CupertinoIcons.keyboard,
                          open: () => _manual(),
                        ),
                      ],
                      label: strings.otherWays,
                      inset: 48,
                    ),
                    Caption(strings.pairHint),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
