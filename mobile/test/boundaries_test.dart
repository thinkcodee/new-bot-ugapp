import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Demo data, device state and shared UI stay within their boundaries', () {
    final violations = <String>[];
    for (final file in Directory(
      'lib',
    ).listSync(recursive: true).whereType<File>()) {
      if (!file.path.endsWith('.dart')) continue;
      final path = file.uri.pathSegments.skip(1).join('/');
      final source = file.readAsStringSync();
      if (!path.contains('generated/') &&
          RegExp(r'[\u4e00-\u9fff]').hasMatch(source)) {
        violations.add('$path: move visible text to both shared/strings ARBs');
      }
      final unit = parseString(content: source, path: path).unit;
      for (final directive in unit.directives.whereType<UriBasedDirective>()) {
        final imports = [
          directive.uri,
          if (directive is NamespaceDirective)
            for (final condition in directive.configurations) condition.uri,
        ];
        for (final target in imports) {
          final uri = target.stringValue;
          if (uri == null || !allowed(path, uri)) {
            final hint = uri?.endsWith('chat/reading.dart') == true
                ? 'use ui/navigation.dart for routes and ui/dialogs.dart for prompts'
                : 'keep demo, test and UI dependencies behind their entry points';
            violations.add('$path imports $uri: $hint');
          }
        }
      }
    }
    expect(violations, isEmpty);
  });
}

bool allowed(String source, String uri) {
  const platform = {
    'runtime/clean_image.dart': {'dart:ui'},
    'runtime/android_updates.dart': {'dart:io'},
    'runtime/online.dart': {
      'dart:io',
      'package:flutter_secure_storage/flutter_secure_storage.dart',
    },
    'chat/materials.dart': {
      'package:file_selector/file_selector.dart',
      'package:image_picker/image_picker.dart',
      'package:pdfrx/pdfrx.dart',
      'package:share_plus/share_plus.dart',
      'package:speech_to_text/speech_to_text.dart',
    },
    'chat/reading.dart': {'package:markdown/markdown.dart'},
  };
  if (platform[source]?.contains(uri) == true) return true;
  if (source == 'storage/phone_store.dart' &&
      (uri == 'dart:io' || uri == 'package:sqlite3/sqlite3.dart')) {
    return true;
  }
  if (source == 'devices/device.dart') {
    return uri == 'package:flutter/foundation.dart';
  }
  final root = Directory('lib').absolute.uri;
  const package = 'package:new_bot_mobile/';
  if (uri.startsWith('package:') && !uri.startsWith(package)) {
    return const [
      'flutter',
      'cupertino_ui',
      'flutter_localizations',
      'intl',
    ].contains(Uri.parse(uri).pathSegments.first);
  }
  if (uri.startsWith('dart:')) {
    return uri == 'dart:async' || uri == 'dart:math' || uri == 'dart:convert';
  }
  final target = uri.startsWith(package)
      ? root.resolve(uri.substring(package.length))
      : root.resolve(source).resolve(uri);
  if (!target.isScheme('file') || !target.path.startsWith(root.path)) {
    return false;
  }
  final relative = target.path.substring(root.path.length);
  if (source == 'settings/device_settings.dart' &&
      relative == 'chat/reading.dart') {
    return false;
  }
  if (source.startsWith('ui/') &&
      (relative.startsWith('chat/') || relative.startsWith('settings/'))) {
    return false;
  }
  if (relative == 'main_demo.dart') return false;
  return !relative.startsWith('demo/') ||
      source == 'main_demo.dart' ||
      source.startsWith('demo/');
}
