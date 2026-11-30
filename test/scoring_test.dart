import 'dart:convert';
import 'dart:io';

import 'package:ff_app/core/scoring.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('standings match the web app on 3000 made-up days, ties included', () {
    final cases = jsonDecode(File('test/fixtures/standings_cases.json').readAsStringSync()) as List;
    var different = 0;
    for (final c in cases) {
      final matches = [
        for (final m in c['matches'] as List) [for (final r in m as List) MatchResult(r[0] as int, r[1] as int, r[2] as int)]
      ];
      final mine = standingsFor(matches).map((s) => s.figures.join(',')).join(';');
      final theirs = [for (final row in c['standings'] as List) (row as List).join(',')].join(';');
      if (mine != theirs) different++;
    }
    expect(cases.length, 3000);
    expect(different, 0);
  });

  test('a tie goes to Booyahs, then kills, then the latest placement', () {
    // both on 21: slot 2 has the Booyah
    var table = standingsFor([
      [const MatchResult(1, 2, 12), const MatchResult(2, 1, 9)],
    ]);
    expect(table.first.slot, 2);
    // equal points, Booyahs and kills: the better latest placement wins
    table = standingsFor([
      [const MatchResult(3, 2, 4), const MatchResult(4, 3, 4)],
      [const MatchResult(4, 2, 4), const MatchResult(3, 3, 4)],
    ]);
    expect(table.map((s) => s.slot), [4, 3]);
    expect(table.first.total, table.last.total);
  });
}
