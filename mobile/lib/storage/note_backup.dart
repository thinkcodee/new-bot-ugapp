part of 'phone_store.dart';

const maxDocumentBytes = 8000000;
const _maxBackupItems = 1000;

extension NoteBackup on PhoneStore {
  Iterable<String> exportNotes(String bot) sync* {
    final items = <String>[];
    var bytes = 2;
    for (final note in notes(bot).reversed) {
      final row = jsonEncode({'kind': note.kind, 'body': note.body});
      final length = utf8.encode(row).length;
      if (items.length == _maxBackupItems ||
          bytes + length + 1 > maxDocumentBytes) {
        yield '[${items.join(',')}]';
        items.clear();
        bytes = 2;
      }
      bytes += length + (items.isEmpty ? 0 : 1);
      items.add(row);
    }
    yield '[${items.join(',')}]';
  }

  List<({String kind, String body})> previewNotes(String source) {
    if (utf8.encode(source).length > maxDocumentBytes) {
      throw const FormatException();
    }
    final input = jsonDecode(source);
    if (input is! List || input.length > _maxBackupItems) {
      throw const FormatException();
    }
    return [
      for (final row in input)
        if (row case {'kind': String kind, 'body': String body}
            when noteKinds.contains(kind) &&
                body.trim().isNotEmpty &&
                body.length <= 500000)
          (kind: kind, body: body)
        else
          throw const FormatException(),
    ];
  }

  void restoreNotes(String bot, List<({String kind, String body})> items) =>
      _transaction(() {
        for (final item in items) {
          keep(bot, item.body, kind: item.kind);
        }
      });
}
