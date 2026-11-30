/// Points, tie-breakers and the overall standings. The design is adapted from
/// the projects listed in THIRD_PARTY_NOTICES.md.
library;

const placementPoints = {1: 12, 2: 9, 3: 8, 4: 7, 5: 6, 6: 5, 7: 4, 8: 3, 9: 2, 10: 1, 11: 0, 12: 0};
const pointsPerKill = 1;

/// One team's result in one match.
class MatchResult {
  const MatchResult(this.slot, this.placement, this.kills);
  final int slot, placement, kills;
  @override
  String toString() => 'slot $slot placed $placement with $kills';
}

class Standing {
  Standing(this.slot);
  final int slot;
  int played = 0, booyahs = 0, placement = 0, kills = 0, total = 0;

  /// Placement in the latest match the team played, or null.
  int? lastPlacement;

  List<int> get figures => [slot, played, booyahs, placement, kills, total];
}

/// Official order: points, then Booyahs, then kills, then the latest placement.
int officialOrder(Standing a, Standing b) {
  if (a.total != b.total) return b.total - a.total;
  if (a.booyahs != b.booyahs) return b.booyahs - a.booyahs;
  if (a.kills != b.kills) return b.kills - a.kills;
  const never = 1 << 30;
  return (a.lastPlacement ?? never) - (b.lastPlacement ?? never);
}

/// The overall table, best first. [matches] are oldest first. [slots] adds teams
/// that should be listed even without a result.
List<Standing> standingsFor(List<List<MatchResult>> matches, {Iterable<int> slots = const []}) {
  final bySlot = <int, Standing>{};
  final listed = {...slots, for (final m in matches) for (final r in m) r.slot}.toList()..sort();
  for (final slot in listed) {
    bySlot[slot] = Standing(slot);
  }
  for (final match in matches) {
    for (final result in match) {
      final standing = bySlot[result.slot]!;
      final place = placementPoints[result.placement] ?? 0;
      final killScore = result.kills < 0 ? 0 : result.kills * pointsPerKill;
      standing
        ..played += 1
        ..placement += place
        ..kills += killScore
        ..total += place + killScore
        ..lastPlacement = result.placement;
      if (result.placement == 1) standing.booyahs += 1;
    }
  }
  // Dart's sort may reorder equal items, so the slot order settles full ties,
  // as the web app's stable sort does.
  return bySlot.values.toList()
    ..sort((a, b) {
      final order = officialOrder(a, b);
      return order != 0 ? order : a.slot - b.slot;
    });
}
