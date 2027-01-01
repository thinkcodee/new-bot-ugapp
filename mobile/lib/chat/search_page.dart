import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/runtime/accounts.dart';
import 'package:new_bot_mobile/runtime/online.dart';
import 'package:new_bot_mobile/settings/fields.dart';
import 'package:new_bot_mobile/settings/sections.dart';

class SearchPage extends StatefulWidget {
  const SearchPage(this.book, {super.key});
  final ModelBook book;
  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final query = TextEditingController();
  final results = TextEditingController();
  bool busy = false;
  String? error;
  Online? request;

  @override
  void dispose() {
    request?.cancel();
    results.dispose();
    query.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final s = Strings.of(context);
    final book = widget.book;
    final account = book.deepseek;
    final text = query.text.trim();
    if (!book.search || account == null || text.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
      results.clear();
    });
    try {
      final provider = await account.open(account.models.first);
      if (!mounted || !book.search || book.deepseek != account) return;
      request = provider;
      final response = await provider.search(text);
      if (!mounted || !book.search || book.deepseek != account) return;
      results.text = response;
      if (response.isEmpty) error = s.noMatch;
    } on Object {
      if (mounted) error = s.searchFailed;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    return DetailPage(s.webSearch, [
      AbsorbPointer(
        absorbing: busy,
        child: Section([
          Field(
            'DeepSeek',
            query,
            placeholder: s.searchQuery,
            lines: 3,
            focus: true,
            onChange: (_) => setState(() {
              error = null;
              results.clear();
            }),
          ),
        ]),
      ),
      Caption(s.searchServiceHint),
      CupertinoButton.filled(
        onPressed: busy || query.text.trim().isEmpty ? null : _search,
        child: busy ? const CupertinoActivityIndicator() : Text(s.searchAction),
      ),
      const SizedBox(height: 16),
      if (error case final message?) Caption(message),
      if (results.text.isNotEmpty) ...[
        Section([Field(s.searchResults, results, lines: 14, limit: 16000)]),
        CupertinoButton(
          onPressed: () => Navigator.pop(context, results.text),
          child: Text(s.useDraft),
        ),
      ],
    ]);
  }
}
