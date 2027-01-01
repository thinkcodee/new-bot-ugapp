import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:new_bot_mobile/chat/local_actions.dart';
import 'package:new_bot_mobile/chat/reading.dart';
import 'package:new_bot_mobile/devices/bot_avatar.dart';
import 'package:new_bot_mobile/devices/device.dart';
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/handoff/handoffs.dart';
import 'package:new_bot_mobile/handoff/handoff_page.dart';
import 'package:new_bot_mobile/runtime/phone_runtime.dart';
import 'package:new_bot_mobile/settings/sections.dart';
import 'package:new_bot_mobile/storage/phone_store.dart';
import 'package:new_bot_mobile/ui/dialogs.dart';
import 'package:new_bot_mobile/ui/navigation.dart';

class ConversationSearch extends StatefulWidget {
  const ConversationSearch(this.local, this.jobs, this.open, {super.key});
  final PhoneRuntime local;
  final Handoffs? jobs;
  final ValueChanged<Bot> open;
  @override
  State<ConversationSearch> createState() => _SearchState();
}

class _SearchState extends State<ConversationSearch> {
  final input = TextEditingController();
  final results = <MatchRow>[];
  final library = <MatchRow>[];
  String term = '';
  bool more = false, moreNotes = false, busy = false;
  Timer? timer;
  int revision = 0;
  PhoneStore get store => widget.local.store;

  @override
  void dispose() {
    timer?.cancel();
    input.dispose();
    super.dispose();
  }

  void search(String value) {
    timer?.cancel();
    revision++;
    setState(() {
      term = value.trim().toLowerCase();
      results.clear();
      library.clear();
      busy = more = moreNotes = term.isNotEmpty;
    });
    if (busy) timer = Timer(const Duration(milliseconds: 200), load);
  }

  Future<void> load() async {
    final current = revision;
    final ids = widget.local.bots.map((bot) => bot.id).toList();
    bool cancelled() => !mounted || revision != current;
    setState(() => busy = true);
    for (final notes in [false, true]) {
      if (notes ? !moreNotes : !more) continue;
      final rows = notes ? library : results;
      final found = await store.matchPage(
        ids,
        term,
        cancelled,
        library: notes,
        before: rows.lastOrNull?.seq,
      );
      if (cancelled()) return;
      rows.addAll(found);
      if (notes) {
        moreNotes = found.length == 30;
      } else {
        more = found.length == 30;
      }
    }
    setState(() => busy = false);
  }

  void latest(Bot bot) {
    store.rememberSearch(term);
    widget.local.phone.thread(bot).scrollOffset = 0;
    widget.open(bot);
  }

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final bots = {for (final bot in widget.local.bots) bot.id: bot};
    final matches = bots.values.where(
      (b) => b.label(s).toLowerCase().contains(term),
    );
    final recent = term.isEmpty ? store.searches : <String>[];
    return Column(
      children: [
        CupertinoSearchTextField(
          controller: input,
          autofocus: true,
          placeholder: s.search,
          onChanged: search,
        ),
        Expanded(
          child: ListView(
            key: ValueKey(term),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.symmetric(vertical: 12),
            children: [
              if (recent.isNotEmpty)
                Section([
                  for (final value in recent)
                    Entry(
                      value,
                      icon: CupertinoIcons.clock,
                      open: () {
                        input.text = value;
                        search(value);
                      },
                    ),
                  Entry(
                    s.removeItem,
                    icon: CupertinoIcons.trash,
                    open: () =>
                        setState(() => store.setOption('recentTerms', '[]')),
                  ),
                ], label: s.recentTerms),
              if (term.isNotEmpty) ...[
                if (matches.isNotEmpty)
                  Section([
                    for (final bot in matches)
                      Entry(
                        bot.label(s),
                        leading: BotAvatar(bot, size: 34),
                        open: () => latest(bot),
                      ),
                  ], label: s.bots),
                if (results.isNotEmpty)
                  Section([
                    for (final row in results)
                      if (bots[row.bot] case final bot?)
                        Entry(
                          markdownPreview(row.text),
                          leading: BotAvatar(bot, size: 34),
                          subtitle:
                              '${bot.label(s)} · #${row.seq} · ${s.contextTitle}',
                          open: () async {
                            store.rememberSearch(term);
                            final show = await page<bool>(
                              context,
                              MessageContext(
                                widget.local,
                                bot,
                                row.seq,
                                widget.jobs,
                              ),
                            );
                            if (mounted && show == true) latest(bot);
                          },
                        ),
                  ], label: s.history),
                if (library.isNotEmpty)
                  Section([
                    for (final row in library)
                      if (bots[row.bot] case final bot?)
                        Entry(
                          row.text,
                          icon: CupertinoIcons.doc_text,
                          subtitle: bot.label(s),
                          open: () {
                            store.rememberSearch(term);
                            final note = store.note(bot.id, row.seq);
                            if (note == null) {
                              notice(context, s.contextMissing);
                              return;
                            }
                            openNote(context, widget.local, bot, note);
                          },
                        ),
                  ], label: s.library),
                if (busy)
                  const CupertinoActivityIndicator()
                else if (more || moreNotes)
                  CupertinoButton(onPressed: load, child: Text(s.moreMatches))
                else if (results.isEmpty && library.isEmpty && matches.isEmpty)
                  Caption(s.emptySearch),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class MessageContext extends StatefulWidget {
  const MessageContext(
    this.local,
    this.bot,
    this.sequence,
    this.jobs, {
    super.key,
    this.latest = true,
  });
  final PhoneRuntime local;
  final Bot bot;
  final int sequence;
  final Handoffs? jobs;
  final bool latest;
  @override
  State<MessageContext> createState() => _ContextState();
}

class _ContextState extends State<MessageContext> {
  late int focus = widget.sequence;
  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final local = widget.local, bot = widget.bot;
    final rows = local.store.around(bot.id, focus);
    final split = rows.indexWhere((item) => item.sequence == focus);
    final center = ValueKey(focus);
    final jobs = widget.jobs;
    Widget bubble(Message row) => Bubble(
      row.text,
      bot: bot,
      mine: row.isUser,
      at: row.at,
      model: row.model,
      selected: row.sequence == focus,
      onHold: () => localActions(
        context,
        local,
        bot,
        jobs,
        content: row.text,
        anchor: row.sequence,
      ),
    );
    Widget step(String label, int sequence) => CupertinoButton(
      onPressed: () => setState(() => focus = sequence),
      child: Text(label),
    );
    return CupertinoPageScaffold(
      navigationBar: CupertinoNavigationBar(middle: Text(bot.label(s))),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Column(
            children: [
              Caption('${s.contextTitle} · #$focus'),
              Expanded(
                child: split < 0
                    ? Center(child: Text(s.contextMissing))
                    : CustomScrollView(
                        key: ValueKey(focus),
                        center: center,
                        anchor: split == 0 ? 0 : .23,
                        slivers: [
                          SliverList.list(
                            children: [
                              for (final row
                                  in rows.take(split).toList().reversed)
                                bubble(row),
                              if (split == 16)
                                step(s.contextEarlier, rows.first.sequence),
                            ],
                          ),
                          SliverList.list(
                            key: center,
                            children: [
                              bubble(rows[split]),
                              if (jobs != null) ...[
                                CupertinoButton(
                                  alignment: Alignment.centerLeft,
                                  onPressed: () => openHandoff(
                                    context,
                                    jobs,
                                    bot.id,
                                    rows[split].text,
                                    anchor: focus,
                                  ),
                                  child: Text(s.handoff),
                                ),
                                ListenableBuilder(
                                  listenable: jobs,
                                  builder: (context, _) => Column(
                                    children: [
                                      for (final item
                                          in local.store.handoffs.atMessage(
                                            bot.id,
                                            focus,
                                          ))
                                        HandoffCard(service: jobs, item: item),
                                    ],
                                  ),
                                ),
                              ],
                              for (final row in rows.skip(split + 1))
                                bubble(row),
                              if (rows.length - split == 17)
                                step(s.contextLater, rows.last.sequence),
                            ],
                          ),
                        ],
                      ),
              ),
              if (widget.latest)
                CupertinoButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: Text(s.contextLatest),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
