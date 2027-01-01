import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/theme.dart';
import 'package:new_bot_mobile/devices/device.dart';
import 'package:new_bot_mobile/devices/bot_avatar.dart';
import 'package:new_bot_mobile/runtime/phone_scope.dart';
import 'package:new_bot_mobile/ui/dialogs.dart';

void copyText(String text) => Clipboard.setData(ClipboardData(text: text));

String messageTime(Strings strings, int seconds, {DateTime? now}) {
  const offset = Duration(hours: 8);
  final sent = DateTime.fromMillisecondsSinceEpoch(
    seconds * 1000,
    isUtc: true,
  ).add(offset);
  final today = (now ?? DateTime.now()).toUtc().add(offset);
  String two(int value) => value.toString().padLeft(2, '0');
  final date = DateTime.utc(sent.year, sent.month, sent.day);
  final days = DateTime.utc(
    today.year,
    today.month,
    today.day,
  ).difference(date).inDays;
  final day = switch (days) {
    0 => strings.today,
    1 => strings.yesterday,
    _ => [
      if (today.year != sent.year) sent.year,
      two(sent.month),
      two(sent.day),
    ].join('/'),
  };
  return '$day ${two(sent.hour)}:${two(sent.minute)}';
}

class Bubble extends StatelessWidget {
  const Bubble(
    this.text, {
    super.key,
    required this.mine,
    this.onHold,
    this.onTap,
    this.at,
    this.model,
    this.selected = false,
    this.bot,
  });
  final String text;
  final Bot? bot;
  final bool mine, selected;
  final VoidCallback? onHold, onTap;
  final int? at;
  final String? model;
  @override
  Widget build(BuildContext context) {
    final colored =
        mine && bot != null && PhoneScope.of(context)?.useBotColor == true;
    final background = colored
        ? bot!.tint(CupertinoTheme.brightnessOf(context))
        : (mine ? Palette.ink : Palette.bubble).resolveFrom(context);
    final details = [
      if (at case final seconds?) messageTime(Strings.of(context), seconds),
      if (model case final name? when !mine && name.isNotEmpty) name,
    ].join(' · ');
    return GestureDetector(
      onLongPress: onHold,
      onTap: onTap,
      child: Align(
        alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: mine
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            children: [
              Container(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width * .83,
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 15,
                  vertical: 11,
                ),
                decoration: BoxDecoration(
                  border: selected
                      ? Border.all(
                          color: Palette.accent.resolveFrom(context),
                          width: 2,
                        )
                      : null,
                  borderRadius: cardRadius,
                  color: background,
                ),
                child: DefaultTextStyle.merge(
                  style: Font.body.copyWith(
                    color: background.computeLuminance() > .18
                        ? CupertinoColors.black
                        : CupertinoColors.white,
                  ),
                  child: Reading(text),
                ),
              ),
              if (details.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4, left: 4, right: 4),
                  child: Text(
                    details,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Font.detail.copyWith(
                      fontSize: 12,
                      color: Palette.soft.resolveFrom(context),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ChineseStrong extends md.InlineSyntax {
  _ChineseStrong()
    : super(
        r'\*\*(?=[\u2018-\u201f\u3001-\u303f\uff01-\uff65]|[^*\n]*[\u2018-\u201f\u3001-\u303f\uff01-\uff65]\*\*)([^\s*](?:[^*\n]*[^\s*])?)\*\*(?!\*)',
      );

  @override
  bool onMatch(md.InlineParser parser, Match match) {
    parser.addNode(
      md.Element('strong', parser.document.parseInline(match[1]!)),
    );
    return true;
  }
}

List<md.Node> _parseMarkdown(String source) {
  final document = md.Document(
    extensionSet: md.ExtensionSet.gitHubFlavored,
    inlineSyntaxes: [_ChineseStrong()],
    encodeHtml: false,
  );
  final nodes = document.parse(source);
  if (nodes case [
    md.Element(
      tag: 'pre',
      children: [
        md.Element(
          tag: 'code',
          attributes: {'class': 'language-markdown' || 'language-md'},
          textContent: final body,
        ),
      ],
    ),
  ]) {
    return document.parse(body);
  }
  return nodes;
}

String markdownPreview(String source) {
  final excerpt = source.length > 1000 ? source.substring(0, 1000) : source;
  return _parseMarkdown(excerpt)
      .map((node) => node.textContent)
      .join(' ')
      .trim();
}

class Reading extends StatelessWidget {
  const Reading(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) {
    if (!RegExp(r'[#*`>|_\[\]\n~]|^\s*(?:[-+]|\d+[.)])\s|^---')
        .hasMatch(text)) {
      return Text(text, style: Font.body);
    }
    return _blocks(context, _parseMarkdown(text));
  }
}

Widget _document(String source) {
  final nodes = _parseMarkdown(source);
  return ListView.separated(
    padding: const EdgeInsets.all(18),
    itemCount: nodes.length,
    itemBuilder: (context, index) => _block(context, nodes[index]),
    separatorBuilder: (_, _) => const SizedBox(height: 8),
  );
}

Widget _blocks(BuildContext context, List<md.Node> nodes) => Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  mainAxisSize: MainAxisSize.min,
  children: [
    for (final (index, node) in nodes.indexed)
      Padding(
        padding: EdgeInsets.only(top: index == 0 ? 0 : 8),
        child: _block(context, node),
      ),
  ],
);

Widget _block(BuildContext context, md.Node node) {
  if (node is! md.Element) return Text(node.textContent, style: Font.body);
  final children = node.children ?? const <md.Node>[];
  switch (node.tag) {
    case 'hr':
      return Container(height: 1, color: Palette.line.resolveFrom(context));
    case 'blockquote':
      return Container(
        decoration: BoxDecoration(
          border: Border(
            left: BorderSide(
              width: 3,
              color: Palette.accent.resolveFrom(context),
            ),
          ),
        ),
        padding: const EdgeInsets.only(left: 10),
        child: _blocks(context, children),
      );
    case 'ul':
    case 'ol':
      final start = int.tryParse(node.attributes['start'] ?? '') ?? 1;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (index, item) in children.whereType<md.Element>().indexed)
            Padding(
              padding: EdgeInsets.only(top: index == 0 ? 0 : 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (item.attributes['class'] != 'task-list-item')
                    Text(
                      node.tag == 'ol' ? '${start + index}.  ' : '•  ',
                      style: Font.body,
                    ),
                  Flexible(
                    child: _listItem(context, item.children ?? const []),
                  ),
                ],
              ),
            ),
        ],
      );
    case 'pre':
      final code = node.textContent;
      return _scrollable(
        context,
        code,
        Text(
          code.endsWith('\n') ? code.substring(0, code.length - 1) : code,
          style: const TextStyle(
            fontFamily: 'monospace',
            fontSize: 14,
            height: 1.45,
          ),
        ),
      );
    case 'table':
      final rows = [
        for (final group in children.whereType<md.Element>())
          for (final row
              in (group.children ?? const <md.Node>[]).whereType<md.Element>())
            (row.children ?? const <md.Node>[])
                .whereType<md.Element>()
                .toList(),
      ];
      final data = rows
          .map((row) => row.map((cell) => cell.textContent).join('\t'))
          .join('\n');
      return _scrollable(
        context,
        data,
        Table(
          defaultColumnWidth: const IntrinsicColumnWidth(),
          border: TableBorder.all(color: Palette.line.resolveFrom(context)),
          children: [
            for (final row in rows)
              TableRow(
                decoration: row.firstOrNull?.tag == 'th'
                    ? BoxDecoration(color: Palette.bubble.resolveFrom(context))
                    : null,
                children: [
                  for (final cell in row)
                    Container(
                      constraints: BoxConstraints(
                        maxWidth: MediaQuery.sizeOf(context).width * .58,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      child: Text.rich(
                        _span(context, cell),
                        style: Font.preview,
                      ),
                    ),
                ],
              ),
          ],
        ),
      );
  }
  return Text.rich(_span(context, node), style: Font.body);
}

Widget _listItem(BuildContext context, List<md.Node> nodes) {
  final parts = <md.Node>[];
  var inline = <md.Node>[];
  void flush() {
    if (inline.isEmpty) return;
    parts.add(md.Element('p', inline));
    inline = [];
  }

  for (final node in nodes) {
    if (node is md.Element &&
        const {
          'ul',
          'ol',
          'p',
          'blockquote',
          'pre',
          'table',
          'hr',
        }.contains(node.tag)) {
      flush();
      parts.add(node);
    } else {
      inline.add(node);
    }
  }
  flush();
  return _blocks(context, parts);
}

Widget _scrollable(BuildContext context, String data, Widget child) =>
    Container(
      decoration: BoxDecoration(
        color: Palette.surface.resolveFrom(context),
        borderRadius: BorderRadius.circular(9),
      ),
      padding: const EdgeInsets.only(left: 10, top: 6, bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DefaultTextStyle.merge(
                style: Font.body.copyWith(
                  color: Palette.ink.resolveFrom(context),
                ),
                child: child,
              ),
            ),
          ),
          CupertinoButton(
            padding: EdgeInsets.zero,
            onPressed: () => copyText(data),
            child: Icon(
              CupertinoIcons.doc_on_doc,
              size: 17,
              semanticLabel: Strings.of(context).copyText,
            ),
          ),
        ],
      ),
    );

TextSpan _span(BuildContext context, md.Node node) {
  if (node is! md.Element) return TextSpan(text: node.textContent);
  final children = node.children ?? [];
  final url = node.attributes['href'];
  final web =
      node.tag == 'a' &&
      url != null &&
      ['https', 'http'].contains(Uri.tryParse(url)?.scheme);
  return TextSpan(
    style: switch (node.tag) {
      'strong' || 'th' => const TextStyle(fontWeight: FontWeight.w700),
      'h1' => const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
      'h2' => const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
      'h3' ||
      'h4' ||
      'h5' ||
      'h6' => const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
      'em' => const TextStyle(fontStyle: FontStyle.italic),
      'del' => const TextStyle(decoration: TextDecoration.lineThrough),
      'code' => TextStyle(
        fontFamily: 'monospace',
        fontSize: 14,
        color: Palette.ink.resolveFrom(context),
        backgroundColor: Palette.line.resolveFrom(context),
      ),
      'a' when web => const TextStyle(decoration: TextDecoration.underline),
      _ => null,
    },
    children: [
      if (node.tag == 'br') const TextSpan(text: '\n'),
      if (node.tag == 'input')
        TextSpan(text: node.attributes.containsKey('checked') ? '☑ ' : '☐ '),
      if (node.tag == 'img') TextSpan(text: node.attributes['alt'] ?? ''),
      for (final child in children) _span(context, child),
      if (web && node.textContent != url) TextSpan(text: ' ($url)'),
    ],
  );
}

class Reader extends StatelessWidget {
  const Reader(
    this.title,
    this.text, {
    super.key,
    this.actions = const [],
    this.plain = false,
    this.guard,
    this.valid,
  });
  final String title, text;
  final bool plain;
  final List<Widget> actions;
  final Listenable? guard;
  final bool Function()? valid;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([guard]),
    builder: (context, child) {
      final strings = Strings.of(context);
      if (valid?.call() == false) {
        return CupertinoPageScaffold(
          navigationBar: const CupertinoNavigationBar(),
          child: Center(child: Text(strings.offline)),
        );
      }
      return CupertinoPageScaffold(
        navigationBar: CupertinoNavigationBar(
          middle: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
          trailing: CupertinoButton(
            padding: EdgeInsets.zero,
            onPressed: () => copyText(text),
            child: Text(strings.copyText),
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: plain
                    ? ListView(
                        padding: const EdgeInsets.all(18),
                        children: [Text(text, style: Font.body)],
                      )
                    : _document(text),
              ),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height * .25,
                ),
                child: SingleChildScrollView(
                  child: Wrap(
                    alignment: WrapAlignment.center,
                    children: [
                      CupertinoButton(
                        onPressed: () => revise(
                          context,
                          strings.selectText,
                          text,
                          action: strings.done,
                          guard: guard,
                          valid: valid,
                        ),
                        child: Text(strings.selectText),
                      ),
                      ...actions,
                    ],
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
