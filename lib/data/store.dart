import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// Small things that the app remembers, each under its own name.
abstract class Store {
  /// Null when there is nothing, or when it cannot be read.
  Future<Object?> read(String name);
  Future<void> write(String name, Object? value);
}

/// One file for each name.
class FileStore implements Store {
  FileStore(this._folder);
  final Directory _folder;
  Future<void> _writing = Future.value();

  File _file(String name) => File('${_folder.path}/$name.json');

  @override
  Future<Object?> read(String name) async {
    try {
      return jsonDecode(await _file(name).readAsString());
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    }
  }

  @override
  Future<void> write(String name, Object? value) {
    final text = jsonEncode(value);
    return _writing = _writing.then((_) async {
      try {
        // A full copy first, so that a crash cannot leave half a file.
        final copy = File('${_file(name).path}.new');
        await copy.writeAsString(text, flush: true);
        await copy.rename(_file(name).path);
      } on FileSystemException catch (e) {
        debugPrint('$name could not be saved: $e');
      }
    });
  }
}

/// Forgets everything when the app closes.
class MemoryStore implements Store {
  final values = <String, String>{};

  @override
  Future<Object?> read(String name) async {
    final text = values[name];
    return text == null ? null : jsonDecode(text);
  }

  @override
  Future<void> write(String name, Object? value) async => values[name] = jsonEncode(value);
}
