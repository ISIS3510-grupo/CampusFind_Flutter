// Sprint 4 BQ (Jhostin, Type 4 - Benefits from data):
// "On which days and at what times do found items arrive at the Lost & Found
// office, and when do students come to claim them, so the office can plan
// its staff shifts?"
//
// Found items (foundItems.createdAt) and claims (claims.createdAt) of the last
// weeks are grouped by weekday and by office time block. Computed in a worker
// isolate because it walks every timestamp of the period.

// Office time blocks, in Bogotá time.
enum OfficeBlock {
  morning('7-10', 7, 10),
  midday('10-13', 10, 13),
  afternoon('13-16', 13, 16),
  evening('16-19', 16, 19),
  outside('Other', 0, 0);

  const OfficeBlock(this.label, this.fromHour, this.toHour);

  final String label;
  final int fromHour;
  final int toHour;

  static OfficeBlock of(int hour) {
    for (final block in values) {
      if (block != outside && hour >= block.fromHour && hour < block.toHour) {
        return block;
      }
    }
    return outside;
  }
}

const bogotaOffset = Duration(hours: 5);

const weekdayLabels = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

class OfficeActivity {
  const OfficeActivity({
    required this.foundBySlot,
    required this.claimsBySlot,
    required this.days,
    required this.totalFound,
    required this.totalClaims,
  });

  // [weekday 0..6][block 0..4] -> count.
  final List<List<int>> foundBySlot;
  final List<List<int>> claimsBySlot;
  final int days;
  final int totalFound;
  final int totalClaims;

  static const empty = OfficeActivity(
    foundBySlot: [],
    claimsBySlot: [],
    days: 0,
    totalFound: 0,
    totalClaims: 0,
  );

  bool get isEmpty => totalFound == 0 && totalClaims == 0;

  int demandAt(int weekday, int block) =>
      foundBySlot[weekday][block] + claimsBySlot[weekday][block];

  int get maxDemand {
    var max = 0;
    for (var d = 0; d < 7; d++) {
      for (var b = 0; b < OfficeBlock.values.length; b++) {
        final value = demandAt(d, b);
        if (value > max) max = value;
      }
    }
    return max;
  }

  // Weekday and block with the most found items plus claims.
  (int weekday, OfficeBlock block)? get busiestSlot {
    if (isEmpty) return null;
    var best = (0, 0);
    var bestValue = -1;
    for (var d = 0; d < 7; d++) {
      for (var b = 0; b < OfficeBlock.values.length; b++) {
        final value = demandAt(d, b);
        if (value > bestValue) {
          bestValue = value;
          best = (d, b);
        }
      }
    }
    return (best.$1, OfficeBlock.values[best.$2]);
  }

  // Weekday totals, used for the bar chart.
  List<int> foundByWeekday() => [
    for (final row in foundBySlot) row.fold(0, (a, b) => a + b),
  ];

  List<int> claimsByWeekday() => [
    for (final row in claimsBySlot) row.fold(0, (a, b) => a + b),
  ];

  Map<String, Object?> toJson() => {
    'found': foundBySlot,
    'claims': claimsBySlot,
    'days': days,
    'totalFound': totalFound,
    'totalClaims': totalClaims,
  };

  // A grid that is not 7 x blocks (for example an old or damaged snapshot)
  // becomes an empty activity instead of breaking the chart.
  factory OfficeActivity.fromJson(Map<String, Object?> json) {
    List<List<int>>? grid(Object? value) {
      try {
        final rows = [
          for (final row in (value as List))
            [for (final cell in (row as List)) (cell as num).toInt()],
        ];
        final valid =
            rows.length == 7 &&
            rows.every((row) => row.length == OfficeBlock.values.length);
        return valid ? rows : null;
      } catch (_) {
        return null;
      }
    }

    final found = grid(json['found']);
    final claims = grid(json['claims']);
    if (found == null || claims == null) return empty;
    return OfficeActivity(
      foundBySlot: found,
      claimsBySlot: claims,
      days: (json['days'] as num?)?.toInt() ?? 0,
      totalFound: (json['totalFound'] as num?)?.toInt() ?? 0,
      totalClaims: (json['totalClaims'] as num?)?.toInt() ?? 0,
    );
  }
}

// Input of the isolate: epoch milliseconds only, so the message is cheap to
// copy between isolates.
class OfficeActivityInput {
  const OfficeActivityInput({
    required this.foundMillis,
    required this.claimMillis,
    required this.days,
  });

  final List<int> foundMillis;
  final List<int> claimMillis;
  final int days;
}

// Top-level so it can run inside Isolate.run.
OfficeActivity computeOfficeActivity(OfficeActivityInput input) {
  List<List<int>> emptyGrid() =>
      List.generate(7, (_) => List.filled(OfficeBlock.values.length, 0));

  void fill(List<List<int>> grid, List<int> millis) {
    for (final value in millis) {
      // Office time in Bogotá (UTC-5, no daylight saving), whatever the
      // time zone of the phone is.
      final local = DateTime.fromMillisecondsSinceEpoch(
        value,
        isUtc: true,
      ).subtract(bogotaOffset);
      grid[local.weekday - 1][OfficeBlock.of(local.hour).index]++;
    }
  }

  final found = emptyGrid();
  final claims = emptyGrid();
  fill(found, input.foundMillis);
  fill(claims, input.claimMillis);
  return OfficeActivity(
    foundBySlot: found,
    claimsBySlot: claims,
    days: input.days,
    totalFound: input.foundMillis.length,
    totalClaims: input.claimMillis.length,
  );
}
