/// Saved match days: one file per day in the app's own folder, plus a note of
/// which day is open. Switching days never moves another day's data.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'match_day.dart';

class DayStore {
  DayStore(this.root);
  final Directory root;
  Future<void> _queue = Future.value();

  Directory get _days => Directory('${root.path}${Platform.pathSeparator}days');
  File get _openNote => File('${root.path}${Platform.pathSeparator}open-day.txt');

  File _fileFor(String id) {
    // ids can come from a day file, so they never become a path
    final safe = id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    return File('${_days.path}${Platform.pathSeparator}$safe.json');
  }

  /// Writes are done one at a time, each to a spare file that then replaces the
  /// old one, so a stopped write cannot leave half a day.
  Future<void> _replace(File file, String text) {
    final next = _queue.then((_) async {
      await file.parent.create(recursive: true);
      final spare = File('${file.path}.new');
      await spare.writeAsString(text, flush: true);
      await spare.rename(file.path);
    });
    _queue = next.catchError((_) {});
    return next;
  }

  Future<void> save(MatchDay day) {
    day.updatedAt = DateTime.now().millisecondsSinceEpoch;
    return _replace(_fileFor(day.id), jsonEncode(day.toJson()));
  }

  Future<void> markOpen(MatchDay day) => _replace(_openNote, day.id);

  Future<MatchDay?> read(String id) async {
    final file = _fileFor(id);
    if (!await file.exists()) return null;
    return MatchDay.fromJson(jsonDecode(await file.readAsString()));
  }

  Future<void> delete(String id) async {
    await _queue;
    final file = _fileFor(id);
    if (await file.exists()) await file.delete();
    final work = _workFile(id);
    if (await work.exists()) await work.delete();
    final shots = _shotFolder(id);
    if (await shots.exists()) await shots.delete(recursive: true);
  }

  /* ---------- unfinished work and screenshot copies ---------- */

  static String _safeId(String id) => id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');

  File _workFile(String id) => File('${root.path}${Platform.pathSeparator}work${Platform.pathSeparator}${_safeId(id)}.json');

  Directory _shotFolder(String id) => Directory('${root.path}${Platform.pathSeparator}screenshots${Platform.pathSeparator}${_safeId(id)}');

  File shotFile(String dayId, String name) => File('${_shotFolder(dayId).path}${Platform.pathSeparator}$name');

  Future<void> saveShot(String dayId, String name, List<int> bytes) async {
    final file = shotFile(dayId, name);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes, flush: true);
  }

  /// The copy's bytes, or null when it is gone.
  Future<Uint8List?> readShot(String dayId, String name) async {
    final file = shotFile(dayId, name);
    return await file.exists() ? file.readAsBytes() : null;
  }

  Future<void> deleteShot(String dayId, String name) async {
    final file = shotFile(dayId, name);
    if (await file.exists()) await file.delete();
  }

  Future<void> saveWork(String dayId, Map<String, Object?> work) => _replace(_workFile(dayId), jsonEncode(work));

  /// Unfinished work, or null. Damaged work is ignored; saved matches are separate.
  Future<Map<String, dynamic>?> readWork(String dayId) async {
    await _queue;
    try {
      final file = _workFile(dayId);
      if (!await file.exists()) return null;
      final raw = jsonDecode(await file.readAsString());
      return raw is Map<String, dynamic> ? raw : null;
    } on Object {
      return null;
    }
  }

  /// Every readable day, newest first, and the names of files that could not be
  /// read. Those are left as they are.
  Future<(List<MatchDay>, List<String>)> all() async {
    await _queue;
    final days = <MatchDay>[];
    final unreadable = <String>[];
    if (await _days.exists()) {
      await for (final entry in _days.list()) {
        if (entry is! File || !entry.path.endsWith('.json')) continue;
        try {
          days.add(MatchDay.fromJson(jsonDecode(await entry.readAsString())));
        } on Object {
          unreadable.add(entry.uri.pathSegments.last);
        }
      }
    }
    days.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return (days, unreadable);
  }

  /// The day that was open last, or a new one. A note about a problem comes with
  /// it when the last day could not be read.
  Future<(MatchDay, String?)> openLast() async {
    String? id;
    if (await _openNote.exists()) id = (await _openNote.readAsString()).trim();
    if (id != null && id.isNotEmpty) {
      try {
        final day = await read(id);
        if (day != null) return (day, null);
      } on Object {
        final day = MatchDay();
        await markOpen(day);
        return (day, 'The day you had open could not be read. Its file was left untouched, and a new day was started.');
      }
    }
    final day = MatchDay();
    await markOpen(day);
    return (day, null);
  }
}
