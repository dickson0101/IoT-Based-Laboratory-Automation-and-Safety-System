/// A stretch of time, in minutes after midnight.
typedef TimeRange = ({int start, int end});

/// The free times in opening hours, between the busy times given.
///
/// Busy ranges may overlap and come in any order. Gaps shorter than
/// [shortest] minutes are left out: nobody can book ten minutes.
List<TimeRange> freeTimes({
  required List<TimeRange> busy,
  required int openFrom,
  required int openTo,
  int shortest = 30,
}) {
  final sorted = [
    for (final b in busy)
      if (b.end > openFrom && b.start < openTo) b,
  ]..sort((a, b) => a.start.compareTo(b.start));

  final free = <TimeRange>[];
  var cursor = openFrom;
  for (final b in sorted) {
    if (b.start > cursor) free.add((start: cursor, end: b.start));
    if (b.end > cursor) cursor = b.end;
  }
  if (cursor < openTo) free.add((start: cursor, end: openTo));

  return [
    for (final f in free)
      if (f.end - f.start >= shortest) f,
  ];
}

/// Start times inside [range], every [step] minutes, that leave room for at
/// least [step] minutes.
List<int> startChoices(TimeRange range, {int step = 30}) => [
  for (var m = _roundUp(range.start, step); m + step <= range.end; m += step) m,
];

/// End times after [start] and inside [range], every [step] minutes.
List<int> endChoices(TimeRange range, int start, {int step = 30}) => [
  for (var m = start + step; m <= range.end; m += step) m,
];

int _roundUp(int minute, int step) => ((minute + step - 1) ~/ step) * step;
