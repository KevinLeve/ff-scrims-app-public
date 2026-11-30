/// Match days: team names and the matches played, with their rules.
library;

import 'dart:math';

import 'roster.dart';
import 'scoring.dart';

const dayKind = 'ff-day';
const maxSlot = 240;
const maxDayName = 60;
const maxTeamName = 40;
const defaultMatches = 6;
const maxMatches = 30;
const defaultTeams = 12;
const maxTeams = 24;

/// A screenshot the app keeps its own copy of: [file] is the copy's name,
/// [label] the name the person's file had.
class ShotRef {
  const ShotRef(this.file, this.label);
  final String file, label;

  /// Copy names are made by the app; anything else could point outside its folder.
  static final _safe = RegExp(r'^[A-Za-z0-9_-]{1,80}\.(png|jpg|jpeg|webp)$');

  Map<String, String> toJson() => {'file': file, 'label': label};

  static List<ShotRef> listFrom(Object? raw) => [
        if (raw is List)
          for (final s in raw)
            if (s is Map && s['file'] is String && _safe.hasMatch(s['file'] as String))
              ShotRef(s['file'] as String, s['label'] is String ? _clip(s['label'] as String, 120) : s['file'] as String)
      ];
}

class SeriesMatch {
  SeriesMatch(this.id, this.results, {this.lobbyShots = const [], this.resultShots = const [], this.review});
  final String id;
  final List<MatchResult> results;

  /// The screenshots this match was read from, if the app kept them.
  final List<ShotRef> lobbyShots, resultShots;

  /// What was on the check screen when it was saved, so it can be corrected.
  /// The web app keeps these extra fields as they are.
  final Map<String, dynamic>? review;

  Iterable<String> get files => [for (final s in lobbyShots) s.file, for (final s in resultShots) s.file];

  Map<String, Object> toJson() => {
        'id': id,
        'results': [for (final r in results) {'slot': r.slot, 'placement': r.placement, 'kills': r.kills}],
        if (lobbyShots.isNotEmpty) 'lobbyShots': [for (final s in lobbyShots) s.toJson()],
        if (resultShots.isNotEmpty) 'resultShots': [for (final s in resultShots) s.toJson()],
        'review': ?review,
      };
}

final _random = Random();
String newId(String prefix) => '$prefix-${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}-${_random.nextInt(1 << 30).toRadixString(36)}';

class MatchDay {
  MatchDay({String? id, this.name = '', int? updatedAt, Map<int, String>? names, List<SeriesMatch>? series, List<Roster>? lobby,
      this.plannedMatches, this.teamCount = defaultTeams, this.finishedEarly = false})
      : id = id ?? newId('day'),
        updatedAt = updatedAt ?? DateTime.now().millisecondsSinceEpoch,
        names = names ?? {},
        series = series ?? [],
        lobby = lobby ?? [];

  final String id;
  String name;
  int updatedAt;
  final Map<int, String> names;
  List<SeriesMatch> series;
  List<Roster> lobby;

  /// How many matches the day is meant to have; null until the day is set up.
  int? plannedMatches;
  int teamCount;

  /// The person ended the day before every planned match was played.
  bool finishedEarly;

  bool get needsSetup => plannedMatches == null;

  bool get isFinished => series.isNotEmpty && !needsSetup && (finishedEarly || series.length >= plannedMatches!);

  bool get isEmpty => series.isEmpty && names.isEmpty && lobby.isEmpty && needsSetup && name.isEmpty;

  String nameFor(int slot) => names[slot] ?? 'Slot $slot';

  String get label => '${name.isEmpty ? 'Day without a name' : name} (${series.length} ${series.length == 1 ? 'match' : 'matches'})';

  List<Standing> get standings => standingsFor([for (final m in series) m.results]);

  Map<String, Object> toJson() => {
        'version': 1,
        'kind': dayKind,
        'id': id,
        'name': name,
        'updatedAt': updatedAt,
        'names': {for (final e in names.entries) '${e.key}': e.value},
        'series': [for (final m in series) m.toJson()],
        'lobby': [for (final r in lobby) {'slot': r.slot, 'names': r.names}],
        'plannedMatches': ?plannedMatches,
        'teamCount': teamCount,
        'finishedEarly': finishedEarly,
      };

  /// Reads a saved day. A day with a damaged match is refused as a whole, so a
  /// total can never quietly lose a game.
  static MatchDay fromJson(Object? raw) {
    const refused = FormatException('This is not a saved match day.');
    if (raw is! Map || raw['version'] != 1 || raw['kind'] != dayKind || raw['series'] is! List) throw refused;
    final id = raw['id'];
    if (id is! String || id.isEmpty) throw refused;
    final series = [for (final m in raw['series'] as List) _matchFrom(m)];
    final names = <int, String>{};
    if (raw['names'] is Map) {
      (raw['names'] as Map).forEach((key, value) {
        final slot = int.tryParse('$key');
        if (slot != null && slot >= 1 && slot <= maxSlot && value is String && value.trim().isNotEmpty) {
          names[slot] = _clip(value.trim(), maxTeamName);
        }
      });
    }
    final lobby = <int, Roster>{};
    if (raw['lobby'] is List) {
      for (final entry in raw['lobby'] as List) {
        if (entry is! Map || entry['slot'] is! int || entry['names'] is! List) continue;
        final slot = entry['slot'] as int;
        if (slot < 1 || slot > maxSlot) continue;
        lobby[slot] = Roster(slot, [for (final n in (entry['names'] as List).take(6)) n is String ? _clip(n, 60) : '']);
      }
    }
    return MatchDay(
      id: _clip(id, 60),
      name: raw['name'] is String ? _clip(raw['name'] as String, maxDayName) : '',
      updatedAt: raw['updatedAt'] is num ? (raw['updatedAt'] as num).toInt() : 0,
      names: names,
      series: series,
      lobby: lobby.values.toList()..sort((a, b) => a.slot - b.slot),
      plannedMatches: raw['plannedMatches'] is int ? (raw['plannedMatches'] as int).clamp(1, maxMatches) : null,
      teamCount: raw['teamCount'] is int ? (raw['teamCount'] as int).clamp(2, maxTeams) : defaultTeams,
      finishedEarly: raw['finishedEarly'] == true,
    );
  }

  static SeriesMatch _matchFrom(Object? raw) {
    const damaged = FormatException('A match in this day is damaged, so the day was not loaded.');
    if (raw is! Map || raw['id'] is! String || raw['results'] is! List || (raw['results'] as List).isEmpty) throw damaged;
    final results = <MatchResult>[];
    for (final r in raw['results'] as List) {
      if (r is! Map || r['slot'] is! int || r['placement'] is! int || r['kills'] is! int) throw damaged;
      final result = MatchResult(r['slot'] as int, r['placement'] as int, r['kills'] as int);
      if (result.slot < 1 || result.placement < 1 || result.kills < 0) throw damaged;
      results.add(result);
    }
    if (results.map((r) => r.slot).toSet().length != results.length) throw damaged;
    return SeriesMatch(raw['id'] as String, results,
        lobbyShots: ShotRef.listFrom(raw['lobbyShots']),
        resultShots: ShotRef.listFrom(raw['resultShots']),
        review: raw['review'] is Map<String, dynamic> ? raw['review'] as Map<String, dynamic> : null);
  }
}

String _clip(String value, int length) => value.length > length ? value.substring(0, length) : value;

/// Team names from a pasted list. "3. NAME" or "3) NAME" goes to slot 3; a line
/// without a number takes the slot after the previous line. A name that only
/// starts with digits, like "360 EMPIRE", stays whole.
Map<int, String> parseTeamList(String text) {
  final names = <int, String>{};
  var next = 1;
  for (final line in text.split(RegExp(r'\r?\n'))) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) continue;
    final numbered = RegExp(r'^(\d{1,2})\s*[.):\-]\s*(.*)$').firstMatch(trimmed);
    final slot = numbered == null ? next : int.parse(numbered.group(1)!);
    final name = (numbered == null ? trimmed : numbered.group(2)!).trim();
    next = slot + 1;
    if (slot >= 1 && slot <= maxTeams && name.isNotEmpty) names[slot] = _clip(name, maxTeamName);
  }
  return names;
}

/// Why these rows cannot be used yet, or ''. A rank without its own slot would
/// silently lose that team's points.
String slotProblem(List<(int rank, int? slot)> rows) {
  final open = [for (final (rank, slot) in rows) if (slot == null) rank];
  if (open.isNotEmpty) {
    final one = open.length == 1;
    return 'Rank ${open.join(', ')} ${one ? 'has' : 'have'} no slot, so ${one ? "that team's" : "those teams'"} points would be lost. Give every rank a slot first.';
  }
  final slots = [for (final (_, slot) in rows) slot];
  return slots.toSet().length == slots.length ? '' : 'Fix the slot given to more than one rank first.';
}

Set<String> _signature(List<MatchResult> results) => {for (final r in results) '${r.slot}/${r.placement}/${r.kills}'};

/// The number (from 1) of an earlier match with exactly these results, or null.
int? identicalMatch(List<SeriesMatch> series, List<MatchResult> results) {
  final wanted = _signature(results);
  for (var i = 0; i < series.length; i++) {
    final other = _signature(series[i].results);
    if (other.length == wanted.length && other.containsAll(wanted)) return i + 1;
  }
  return null;
}

/// An earlier match that looks like this one added again after a correction:
/// most slots finished in the same places.
({int number, int same, int of})? likelySameMatch(List<SeriesMatch> series, List<MatchResult> results) {
  for (var i = 0; i < series.length; i++) {
    final places = {for (final r in series[i].results) r.slot: r.placement};
    final same = results.where((r) => places[r.slot] == r.placement).length;
    final of = max(series[i].results.length, results.length);
    if (same >= (of * 0.75).ceil()) return (number: i + 1, same: same, of: of);
  }
  return null;
}

/// The overall table as CSV, with the web app's columns.
String standingsCsv(MatchDay day) {
  final rows = day.standings;
  final lines = ['Rank,Team,Booyahs,Placement Points,Kill Points,Minus Points,Total Points,Avg Placement'];
  for (var i = 0; i < rows.length; i++) {
    final s = rows[i];
    final placements = [for (final m in day.series) for (final r in m.results) if (r.slot == s.slot) r.placement];
    final average = placements.isEmpty ? '' : (placements.reduce((a, b) => a + b) / placements.length).toStringAsFixed(1);
    var name = day.nameFor(s.slot);
    // a spreadsheet would run a name that starts like a formula
    if (RegExp(r'^[=+\-@]').hasMatch(name)) name = "'$name";
    lines.add([i + 1, '"${name.replaceAll('"', '""')}"', s.booyahs, s.placement, s.kills, 0, s.total, average].join(','));
  }
  return lines.join('\n');
}
