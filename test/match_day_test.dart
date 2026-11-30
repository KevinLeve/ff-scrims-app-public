import 'dart:convert';
import 'dart:io';

import 'package:ff_app/core/day_store.dart';
import 'package:ff_app/core/match_day.dart';
import 'package:ff_app/core/scoring.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a pasted team list goes to the right slots', () {
    expect(parseTeamList('1. Alpha\n2) Beta\n\n 10 - 360 Crew'), {1: 'Alpha', 2: 'Beta', 10: '360 Crew'});
  });

  test('a saved day comes back, and a damaged one is refused', () async {
    final folder = await Directory.systemTemp.createTemp('ff_public_test');
    addTearDown(() => folder.delete(recursive: true));
    final store = DayStore(folder);
    final saved = MatchDay(id: 'd', name: 'Cup', plannedMatches: 3, names: {1: 'Alpha'}, series: [
      SeriesMatch('m', const [MatchResult(1, 1, 4)])
    ]);
    await store.save(saved);
    final again = (await store.read('d'))!;
    expect([again.name, again.plannedMatches, again.isFinished, again.standings.single.total], ['Cup', 3, false, 16]);
    expect(() => MatchDay.fromJson(jsonDecode('{"version":1,"kind":"ff-day","id":"x","series":[{"id":"m","results":[]}]}')), throwsFormatException);
  });

  test('CSV quotes names and keeps them from running as formulas', () {
    final day = MatchDay(names: {1: '=SUM(A1)'}, series: [SeriesMatch('m', const [MatchResult(1, 1, 2)])]);
    expect(standingsCsv(day), contains('"\'=SUM(A1)"'));
  });
}
