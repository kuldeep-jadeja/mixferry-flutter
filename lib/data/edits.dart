import 'backend.dart';

/// Move a song right before another one (null: to the end), or take it out.
class Edit {
  const Edit.move(this.track, this.before) : remove = false;
  const Edit.remove(this.track) : before = null, remove = true;
  final String track;
  final String? before;
  final bool remove;
}

class _Line {
  /// Not sent yet.
  final waiting = <Edit>[];

  /// Settles when every edit is sent. Fails with the last error.
  late final Future<void> done;
}

/// Edits of one playlist are saved one after the other, because each one builds on the last.
/// They live outside the screen, so that leaving a playlist and coming back cannot mix old and new songs.
class Edits {
  Edits(this._backend);
  final Backend _backend;
  final _lines = <String, _Line>{};

  Future<void> _send(String playlistId, List<Edit> waiting) async {
    Object? failure;
    while (waiting.isNotEmpty) {
      final edit = waiting.removeAt(0);
      try {
        await (edit.remove
            ? _backend.removeTrack(playlistId, edit.track)
            : _backend.moveTrack(playlistId, edit.track, edit.before));
      } catch (e) {
        failure = e;
      }
    }
    _lines.remove(playlistId);
    if (failure != null) throw failure;
  }

  /// Returns null when earlier edits are still being saved. Then the future of the first one covers this edit too.
  Future<void>? save(String playlistId, Edit edit) {
    if (_lines[playlistId] case final line?) {
      // Only the last place of a song counts.
      if (line.waiting.lastOrNull?.track == edit.track) line.waiting.removeLast();
      line.waiting.add(edit);
      return null;
    }
    final line = _lines[playlistId] = _Line();
    line.waiting.add(edit);
    return line.done = _send(playlistId, line.waiting);
  }

  Future<void>? unsaved(String playlistId) => _lines[playlistId]?.done;
}
