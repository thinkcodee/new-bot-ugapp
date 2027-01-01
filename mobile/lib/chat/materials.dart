import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:new_bot_mobile/devices/bot_avatar.dart';
import 'package:new_bot_mobile/devices/device.dart';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:file_selector/file_selector.dart';
import 'package:image_picker/image_picker.dart';
import 'package:pdfrx/pdfrx.dart' show PdfDocument, pdfrxFlutterInitialize;
import 'package:share_plus/share_plus.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/runtime/phone_runtime.dart';
import 'package:new_bot_mobile/ui/dialogs.dart';
import 'package:new_bot_mobile/storage/phone_store.dart'
    show NoteBackup, maxDocumentBytes;

void appendDraft(PhoneRuntime runtime, String id, String value) {
  final existing = runtime.phone.thread(Bot(id, '')).draft;
  runtime.edit(id, [if (existing.isNotEmpty) existing, value].join('\n'));
  runtime.refresh(id);
}

Future<void> share(BuildContext context, String text) =>
    _share(context, text: text);

Future<void> shareNotes(BuildContext context, Iterable<String> parts) =>
    _share(context, backup: parts);

Future<void> _share(
  BuildContext context, {
  String? text,
  Iterable<String>? backup,
}) async {
  final size = MediaQuery.sizeOf(context);
  try {
    final files = backup
        ?.map(
          (part) =>
              XFile.fromData(utf8.encode(part), mimeType: 'application/json'),
        )
        .toList();
    await SharePlus.instance.share(
      ShareParams(
        sharePositionOrigin: Rect.fromLTWH(
          size.width / 2,
          size.height / 2,
          1,
          1,
        ),
        text: text,
        files: files,
        fileNameOverrides: files == null
            ? null
            : [
                for (var index = 1; index <= files.length; index++)
                  files.length == 1
                      ? 'NewBot.json'
                      : 'NewBot-${index.toString().padLeft(files.length.toString().length, '0')}.json',
              ],
      ),
    );
  } on Exception {
    if (context.mounted) await notice(context, Strings.of(context).localError);
  }
}

bool _isPdf(Uint8List bytes) => switch (bytes) {
  [37, 80, 68, 70, 45, ...] => true,
  _ => false,
};

Future<String> readFile(XFile file) async {
  if (await file.length() > maxDocumentBytes) throw const FormatException();
  final bytes = await file.readAsBytes();
  if (file.name.toLowerCase().endsWith('.pdf') || _isPdf(bytes)) {
    await pdfrxFlutterInitialize();
    final doc = await PdfDocument.openData(bytes);
    try {
      final result = StringBuffer();
      for (final page in doc.pages) {
        result.writeln((await page.loadText())?.fullText ?? '');
        if (result.length > 500000) throw const FormatException();
      }
      if (result.toString().trim().isEmpty) throw const FormatException();
      return result.toString();
    } finally {
      await doc.dispose();
    }
  }
  final data = utf8.decode(bytes);
  if (data.contains('\u0000')) throw const FormatException();
  return data;
}

typedef Excerpt = ({String name, String text, int bytes, bool photo});
Future<Excerpt?> handoffMaterial(BuildContext context, bool photo) async {
  final s = Strings.of(context);
  try {
    final file = photo
        ? await ImagePicker().pickImage(
            source: ImageSource.gallery,
            maxWidth: 1600,
            maxHeight: 1600,
            imageQuality: 85,
          )
        : await openFile();
    if (file == null || !context.mounted) return null;
    final size = await file.length();
    if (size > maxDocumentBytes) throw const FormatException();
    var value = '';
    if (photo) {
      final bytes = await file.readAsBytes();
      if (!context.mounted ||
          !await confirm(
            context,
            s.pickPhoto,
            s.imageExcerpt,
            preview: Image.memory(bytes, cacheWidth: 640, height: 180),
          )) {
        return null;
      }
    } else {
      value = await readFile(file);
      if (value.length > 500000 || value.trim().isEmpty) {
        throw const FormatException();
      }
    }
    while (true) {
      if (!context.mounted) return null;
      final text = await revise(
        context,
        file.name,
        value,
        help: photo ? s.imageExcerpt : s.textExcerpt,
        action: s.useDraft,
      );
      if (text == null || text.trim().isEmpty) return null;
      if (text.trim().length <= 2000) {
        return (name: file.name, text: text.trim(), bytes: size, photo: photo);
      }
      value = text;
      if (context.mounted) await notice(context, s.documentLong);
    }
  } on Object {
    if (context.mounted) await notice(context, s.cannotRead);
  }
  return null;
}

Future<void> importFile(
  BuildContext context,
  PhoneRuntime runtime,
  String id, {
  bool backup = false,
  XFile? incoming,
}) async {
  final strings = Strings.of(context);
  try {
    final file = incoming ?? await openFile();
    if (file == null) return;
    final value = await readFile(file);
    if (!context.mounted) return;
    if (backup) {
      final items = runtime.store.previewNotes(value);
      if (await confirm(
        context,
        strings.importData,
        [
          strings.importPreview,
          '${items.length}',
          ...items.take(5).map((row) => row.body.split('\n').first),
        ].join('\n'),
      )) {
        runtime.store.restoreNotes(id, items);
        runtime.refresh(id);
      }
      return;
    }
    if (value.length > 500000) throw const FormatException();
    final edited = await revise(
      context,
      file.name,
      value,
      action: strings.useDraft,
    );
    if (edited != null && edited.trim().isNotEmpty) {
      appendDraft(runtime, id, edited);
    }
  } on Object {
    if (context.mounted) await notice(context, strings.cannotRead);
  }
}

Future<void> attachImage(
  BuildContext context,
  PhoneRuntime runtime,
  String id,
  bool camera, {
  XFile? incoming,
}) async {
  final strings = Strings.of(context);
  try {
    final file =
        incoming ??
        await ImagePicker().pickImage(
          source: camera ? ImageSource.camera : ImageSource.gallery,
          maxWidth: 1800,
          maxHeight: 1800,
          imageQuality: 85,
          requestFullMetadata: false,
        );
    if (file == null) return;
    if (await file.length() > maxDocumentBytes) throw const FormatException();
    final bytes = await file.readAsBytes();
    final type = switch (bytes) {
      [255, 216, 255, ...] => 'jpeg',
      [137, 80, 78, 71, ...] => 'png',
      _ => throw const FormatException(),
    };
    if (context.mounted &&
        await confirm(
          context,
          strings.useDraft,
          '${strings.imageHelp}\n${bytes.length ~/ 1024} KB',
          preview: Image.memory(bytes, height: 150, cacheWidth: 400),
        )) {
      runtime.change(
        'image/$id',
        'data:image/$type;base64,${base64Encode(bytes)}',
      );
    }
  } on Object {
    if (context.mounted) await notice(context, strings.cannotRead);
  }
}

Future<void> dictate(
  BuildContext context,
  PhoneRuntime runtime,
  String id,
) async {
  final strings = Strings.of(context);
  if (!await confirm(context, strings.dictate, strings.dictateHelp) ||
      !context.mounted) {
    return;
  }
  final speech = SpeechToText();
  var result = '';
  try {
    if (!await speech.initialize()) throw const FormatException();
    if (!context.mounted) return;
    await speech.listen(onResult: (words) => result = words.recognizedWords);
    if (context.mounted) await notice(context, strings.listening);
    await speech.stop();
    if (result.isEmpty) throw const FormatException();
    if (context.mounted) {
      final edited = await revise(
        context,
        strings.dictate,
        result,
        action: strings.useDraft,
      );
      if (edited != null) appendDraft(runtime, id, edited);
    }
  } on Object {
    if (context.mounted) await notice(context, strings.cannotRead);
  }
}

Future<void> retain(
  BuildContext context,
  PhoneRuntime runtime,
  String id,
  String value, {
  bool flow = false,
}) async {
  final strings = Strings.of(context);
  final text = await revise(
    context,
    flow ? strings.saveFlow : strings.keepText,
    value,
    help: flow ? strings.flowHelp : null,
  );
  if (text == null || text.trim().isEmpty) return;
  try {
    runtime.store.keep(id, text, kind: flow ? 'flow' : 'note');
    runtime.refresh(id);
    if (context.mounted) await notice(context, strings.savedText);
  } on Exception {
    if (context.mounted) await notice(context, strings.localError);
  }
}

const inbox = MethodChannel('newbot/inbox');

Future<void> pasteImage(
  BuildContext context,
  PhoneRuntime runtime,
  String id,
) async {
  try {
    final data = await inbox.invokeMethod<Uint8List>('paste');
    if (data == null) throw const FormatException();
    if (context.mounted) {
      await attachImage(
        context,
        runtime,
        id,
        false,
        incoming: XFile.fromData(data, name: 'image.jpg'),
      );
    }
  } on Object {
    if (context.mounted) await notice(context, Strings.of(context).cannotRead);
  }
}

Future<void> quoteOnPhone(
  BuildContext context,
  PhoneRuntime local,
  String text,
  Listenable guard,
  bool Function() valid,
) async {
  final strings = Strings.of(context);
  final labels = {
    for (final bot in local.bots) '${bot.label(strings)} · ${bot.id}': bot.id,
  };
  final label = await choose(
    context,
    labels.keys,
    title: strings.importIncoming,
    guard: guard,
    valid: valid,
  );
  final id = labels[label];
  if (id == null || !context.mounted || !valid()) return;
  final value = await revise(
    context,
    strings.bringToPhone,
    text,
    help: '$label · ${local.recipient(id) ?? strings.noModel}',
    action: strings.useDraft,
    guard: guard,
    valid: valid,
  );
  if (value == null || value.trim().isEmpty || !context.mounted || !valid()) {
    return;
  }
  appendDraft(local, id, value);
  await notice(context, strings.keptDraft);
}

Future<void> incomingMaterial(
  BuildContext context,
  PhoneRuntime runtime,
) async {
  final strings = Strings.of(context);
  try {
    final incoming = await inbox.invokeMethod<Object>('take');
    if (incoming == null || !context.mounted) return;
    final labels = {
      for (final bot in runtime.bots)
        '${bot.label(strings)} · ${bot.id}': bot.id,
    };
    final id =
        labels[await choose(
          context,
          labels.keys,
          title: strings.importIncoming,
        )];
    if (id == null || !context.mounted) return;
    if (incoming case {'bytes': Uint8List bytes}) {
      if (bytes case [255, 216, 255, ...] || [137, 80, 78, 71, ...]) {
        await attachImage(
          context,
          runtime,
          id,
          false,
          incoming: XFile.fromData(bytes, name: 'image'),
        );
      } else {
        await importFile(
          context,
          runtime,
          id,
          incoming: XFile.fromData(
            bytes,
            name: _isPdf(bytes) ? 'input.pdf' : 'input.txt',
          ),
        );
      }
    } else if (incoming case {'text': String text}
        when text.trim().isNotEmpty && text.length <= 500000) {
      final result = await revise(
        context,
        strings.reviewInput,
        text,
        action: strings.useDraft,
      );
      if (result != null) appendDraft(runtime, id, result);
    } else {
      throw const FormatException();
    }
  } on MissingPluginException {
    return;
  } on Object {
    if (context.mounted) await notice(context, strings.cannotRead);
  }
}

Future<void> customPhoto(
  BuildContext context,
  PhoneRuntime runtime,
  String id,
) async {
  final strings = Strings.of(context);
  try {
    final choice = await choose(context, [
      strings.pickPhoto,
      if (runtime.store.option('avatar/$id')?.isNotEmpty == true)
        strings.restore,
    ]);
    if (choice == null) return;
    if (choice == strings.restore) {
      runtime.change('avatar/$id', '');
      return;
    }
    final file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 300,
      maxHeight: 300,
      imageQuality: 84,
      requestFullMetadata: false,
    );
    if (file == null) return;
    final data = await file.readAsBytes();
    if (data.length > 500000) throw const FormatException();
    if (context.mounted &&
        await confirm(
          context,
          strings.save,
          strings.personalPhoto,
          preview: Image.memory(data, height: 140),
        )) {
      runtime.change('avatar/$id', base64Encode(data));
    }
  } on Object {
    if (context.mounted) await notice(context, strings.cannotRead);
  }
}
