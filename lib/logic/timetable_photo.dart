import '../models/lab_models.dart';
import 'json_answer.dart';

/// A piece of text read from a timetable photo, and where it was.
class FoundText {
  const FoundText(this.text, this.left, this.top, this.right, this.bottom);

  final String text;
  final double left, top, right, bottom;
}

/// The classes read from a photo, as rows: day, start, end, subject,
/// lecturer, group, code, weeks; plus anything the reader was unsure of.
class PhotoTimetable {
  const PhotoTimetable(this.rows, this.note);

  final List<List<String>> rows;

  /// Null when the reader had nothing to add.
  final String? note;
}

/// Where a coloured box starting at ([x], [fromY]) stops going down, read
/// from the photo itself, up to [toY]; null when it cannot tell (a white
/// cell, or no picture).
typedef CellEdge = double? Function(double x, double fromY, double toY);

/// Turning a photo's text into a timetable. The phone reads the text; a
/// language model only arranges it, so it never sees the picture itself.
class TimetablePhoto {
  const TimetablePhoto._();

  /// The text with its position, one piece a line, top to bottom and left to
  /// right. Positions are scaled to 0-1000 across the text found, so pieces
  /// in one column share an x range and pieces in one row a y range: that is
  /// how a class is matched to its day and its times.
  static String describeLayout(List<FoundText> pieces) {
    final raw = [
      for (final p in pieces)
        if (p.text.trim().isNotEmpty) p,
    ];
    if (raw.isEmpty) return '';
    // Every line in one day-and-time cell becomes one piece with its place
    // ("Mon, 08:00-09:00"); the rest (titles, notes) is joined by lines.
    final placed = gridHints(raw);
    final cells = <String, List<FoundText>>{};
    for (final p in raw) {
      if (placed[p] case final key?) (cells[key] ??= []).add(p);
    }
    final hints = <FoundText, String>{};
    final found = <FoundText>[];
    for (final MapEntry(:key, :value) in cells.entries) {
      final cell = _join(value);
      found.add(cell);
      hints[cell] = key;
    }
    found.addAll(
      mergeCells([
        for (final p in raw)
          if (!placed.containsKey(p)) p,
      ]),
    );
    var minX = found.first.left, maxX = found.first.right;
    var minY = found.first.top, maxY = found.first.bottom;
    for (final p in found) {
      if (p.left < minX) minX = p.left;
      if (p.right > maxX) maxX = p.right;
      if (p.top < minY) minY = p.top;
      if (p.bottom > maxY) maxY = p.bottom;
    }
    final width = maxX - minX <= 0 ? 1.0 : maxX - minX;
    final height = maxY - minY <= 0 ? 1.0 : maxY - minY;
    int sx(double x) => ((x - minX) / width * 1000).round();
    int sy(double y) => ((y - minY) / height * 1000).round();

    final sorted = [...found]
      ..sort((a, b) {
        final row = sy(a.top).compareTo(sy(b.top));
        return row != 0 ? row : sx(a.left).compareTo(sx(b.left));
      });
    // Short on purpose: the free AI plan allows 8,000 tokens a minute, and
    // a whole week's timetable is a lot of text.
    return [
      for (final p in sorted)
        'x${sx(p.left)}-${sx(p.right)} y${sy(p.top)}-${sy(p.bottom)} '
            '${p.text.trim()}'
            '${hints[p] == null ? '' : ' [${hints[p]}]'}',
    ].join('\n');
  }

  /// The lines of one cell, top to bottom, as one piece.
  static FoundText _join(List<FoundText> lines) {
    final sorted = [...lines]
      ..sort((a, b) {
        final row = a.top.compareTo(b.top);
        return row != 0 ? row : a.left.compareTo(b.left);
      });
    final text = [for (final l in sorted) l.text.trim()].join(' / ');
    var l = sorted.first.left, t = sorted.first.top;
    var r = sorted.first.right, b = sorted.first.bottom;
    for (final x in sorted) {
      if (x.left < l) l = x.left;
      if (x.top < t) t = x.top;
      if (x.right > r) r = x.right;
      if (x.bottom > b) b = x.bottom;
    }
    return FoundText(text, l, t, r, b);
  }

  /// A day label, in English and short ("Mon"), or null: "Mon.", "Monday",
  /// "星期一", "Isnin", in a line of its own (a few words at most).
  static String? dayOf(String text) {
    final t = text.trim().toLowerCase();
    if (t.isEmpty || t.length > 24) return null;
    const chinese = {
      '一': 'Mon', '二': 'Tue', '三': 'Wed', '四': 'Thu', //
      '五': 'Fri', '六': 'Sat', '日': 'Sun', '天': 'Sun',
    };
    final zh = RegExp(r'(星期|周|週|礼拜|禮拜)([一二三四五六日天])').firstMatch(t);
    if (zh != null) return chinese[zh[2]];
    const words = {
      'mon': 'Mon', 'isnin': 'Mon', 'tue': 'Tue', 'selasa': 'Tue', //
      'wed': 'Wed', 'rabu': 'Wed', 'thu': 'Thu', 'khamis': 'Thu', //
      'fri': 'Fri', 'jumaat': 'Fri', 'sat': 'Sat', 'sabtu': 'Sat', //
      'sun': 'Sun', 'ahad': 'Sun',
    };
    final m = RegExp(
      r'(?:^|[^a-z])(mon|tue|wed|thu|fri|sat|sun|isnin|selasa|rabu|khamis|'
      r'jumaat|sabtu|ahad)[a-z]*\.?(?:$|[^a-z])',
    ).firstMatch(t);
    return m == null ? null : words[m[1]];
  }

  /// "0800", "08:00", "8.00am", "8am", or a range of two of them.
  static final _clock = RegExp(
    r'(\d{1,2})(?:[:.]?(\d{2}))?\s*([ap])?\.?m?\.?',
    caseSensitive: false,
  );

  /// A time label: "08:00", "8.30", "0800", "8am", or two of them. A lone
  /// "1" or "12" (a misread, a count) is not one.
  static final _timeWord = RegExp(
    r'^(?:\d{1,2}[:.]\d{2}\s*(?:[ap]\.?m\.?)?|\d{4}|\d{1,2}\s*[ap]\.?m\.?)'
    r'(?:\s*(?:-|/|–|to)+\s*'
    r'(?:\d{1,2}[:.]\d{2}\s*(?:[ap]\.?m\.?)?|\d{4}|\d{1,2}\s*[ap]\.?m\.?))?$',
    caseSensitive: false,
  );

  /// The minutes after midnight of each time in a label, one or two.
  static List<int> _labelMinutes(String label) => [
    for (final m in _clock.allMatches(label)) ?_minutes(m),
  ];

  static int? _minutes(RegExpMatch m) {
    var hour = int.parse(m[1]!);
    // "0800" is one number: hours and minutes run together.
    var minute = int.tryParse(m[2] ?? '') ?? 0;
    if (m[2] == null && m[1]!.length >= 3) return null;
    final ampm = m[3]?.toLowerCase();
    if (ampm == 'p' && hour < 12) hour += 12;
    if (ampm == 'a' && hour == 12) hour = 0;
    if (hour > 23 || minute > 59) return null;
    return hour * 60 + minute;
  }

  static String _hhmm(int minutes) =>
      '${(minutes ~/ 60).toString().padLeft(2, '0')}:'
      '${(minutes % 60).toString().padLeft(2, '0')}';

  /// Where each line sits in the grid, from the day and time labels:
  /// "Mon, 08:00-09:00". The AI then only reads the text, which it does
  /// more reliably and with far less thinking. Lines outside the grid, and
  /// every line when the labels cannot be found, get nothing.
  ///
  /// A row's time may be one label ("0800 / 0900" or "08:00") or two, its
  /// start at the top and its end at the bottom ("0800", "/", "0900"); an
  /// end label is left out, so a row is always from one start to the next.
  static Map<FoundText, String> gridHints(
    List<FoundText> pieces, {
    CellEdge? edge,
  }) {
    final days = [
      for (final p in pieces)
        if (dayOf(p.text) != null) p,
    ];
    if (days.length < 2) return const {};
    double cx(FoundText p) => (p.left + p.right) / 2;
    double cy(FoundText p) => (p.top + p.bottom) / 2;
    double spread(List<double> v) =>
        v.reduce((a, b) => a > b ? a : b) - v.reduce((a, b) => a < b ? a : b);
    // Days across the top (their centres differ in x) or down the side.
    final across =
        spread([for (final d in days) cx(d)]) >
        spread([for (final d in days) cy(d)]);
    double along(FoundText p) => across ? cx(p) : cy(p);
    double lead(FoundText p) => across ? p.top : p.left;
    double tail(FoundText p) => across ? p.bottom : p.right;
    double cross(FoundText p, {bool end = false}) =>
        across ? (end ? p.right : p.left) : (end ? p.bottom : p.top);

    // Time labels sit beside the grid (left of the first day column, or
    // above the first day row); a time inside the grid is a class's own.
    final firstDay = days.map(cross).reduce((a, b) => a < b ? a : b);
    // The height of a line of text, whichever way the grid runs.
    final lineHeights = [for (final p in pieces) p.bottom - p.top]..sort();
    final line = lineHeights[lineHeights.length ~/ 2];
    final allTimes = [
      for (final p in pieces)
        if (dayOf(p.text) == null &&
            _timeWord.hasMatch(p.text.trim().replaceAll(' ', '')) &&
            _labelMinutes(p.text).isNotEmpty &&
            cross(p, end: true) <= firstDay + line)
          p,
    ];

    // Along the time axis; two lines of one label at the same place, in
    // reading order.
    final sortedTimes = [...allTimes]
      ..sort((a, b) {
        final byLead = lead(a).compareTo(lead(b));
        return byLead != 0 ? byLead : cross(a).compareTo(cross(b));
      });
    // Times only go forward down a timetable: a label earlier than one
    // above it is a misread ("1600" read as "1000") and is left out.
    final times = <FoundText>[];
    for (final t in sortedTimes) {
      final m = _labelMinutes(t.text).first;
      if (times.isNotEmpty && m < _labelMinutes(times.last.text).first) {
        continue;
      }
      times.add(t);
    }
    int first(FoundText t) => _labelMinutes(t.text).first;
    // Row starts, and row ends: a label tied to the one before it (much
    // closer to it than to the next), or repeated by the next row's start.
    // An end is kept too: when the phone misses a row's start label, the
    // end of the row above still says when this row begins.
    final gaps = [
      for (var i = 1; i < times.length; i++)
        lead(times[i]) - lead(times[i - 1]),
    ]..sort();
    final typicalGap = gaps.isEmpty ? 0.0 : gaps[gaps.length ~/ 2];
    final marks = <(FoundText, bool)>[]; // (label, is a row end)
    for (var i = 0; i < times.length; i++) {
      final t = times[i];
      var isEnd = false;
      if (i > 0 && first(t) > first(times[i - 1])) {
        final before = lead(t) - lead(times[i - 1]);
        final after = i + 1 < times.length
            ? lead(times[i + 1]) - lead(t)
            : null;
        final repeated =
            i + 1 < times.length && first(times[i + 1]) == first(t);
        // Much closer to the label before than that one is to its own
        // previous: a pair, start and end of one row. (A missed label makes
        // the gap after a label wide; that alone proves nothing.)
        final earlier = i > 1
            ? lead(times[i - 1]) - lead(times[i - 2])
            : typicalGap;
        final tied =
            after != null && before < after * 0.6 && before < earlier * 0.6;
        final starts = [
          for (final (m, end) in marks)
            if (!end) m,
        ];
        isEnd =
            repeated ||
            tied ||
            // The last label, right under a start: the end of the last row.
            (after == null &&
                starts.length >= 2 &&
                before <
                    (lead(starts.last) - lead(starts[starts.length - 2])) *
                        0.6);
      }
      if (!isEnd &&
          marks.isNotEmpty &&
          !marks.last.$2 &&
          first(marks.last.$1) == first(t)) {
        continue; // the same start twice
      }
      marks.add((t, isEnd));
    }
    final starts = [
      for (final (m, end) in marks)
        if (!end) m,
    ];
    // Without time labels, only classes that say their own times are kept,
    // in a grid with the days across the top; days down the side with no
    // hours across is a list, read line by line instead.
    final labelled = starts.length >= 2;
    if (!labelled && !across) return const {};

    final slack = line * 0.6;
    // The grid: below (or right of) the day labels, and beside the time
    // labels when there are any.
    final dayEdge = days.map(tail).reduce((a, b) => a < b ? a : b);
    final timeEdge = labelled
        ? allTimes
              .map((t) => cross(t, end: true))
              .reduce((a, b) => a > b ? a : b)
        : double.negativeInfinity;

    // Where each weekday's column is: from the labels found, a straight
    // line through them, so a label the phone missed ("Mon." not read
    // between nothing and "Tues.") still has its place.
    const order = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final known = [
      for (final d in days) (order.indexOf(dayOf(d.text)!), along(d)),
    ];
    final n = known.length.toDouble();
    final mx = known.map((k) => k.$1).reduce((a, b) => a + b) / n;
    final my = known.map((k) => k.$2).reduce((a, b) => a + b) / n;
    var sxy = 0.0, sxx = 0.0;
    for (final (x, y) in known) {
      sxy += (x - mx) * (y - my);
      sxx += (x - mx) * (x - mx);
    }
    final step = sxx == 0 ? 0.0 : sxy / sxx;
    String dayAt(FoundText p) {
      if (step.abs() < line) {
        // One column only, or no steady spacing: the nearest label.
        var day = days.first;
        for (final d in days) {
          if ((along(d) - along(p)).abs() < (along(day) - along(p)).abs()) {
            day = d;
          }
        }
        return dayOf(day.text)!;
      }
      final index = ((along(p) - my) / step + mx).round().clamp(0, 6);
      return order[index];
    }

    // Lines in the grid, by day column. A column can have two labels
    // ("星期二" and "Tues."): it is the day that counts.
    final columns = <String, List<FoundText>>{};
    for (final p in pieces) {
      if (days.contains(p) || allTimes.contains(p)) continue;
      // A "/" between two time lines, or other marks: not a class.
      if (!RegExp(r'[A-Za-z0-9一-鿿]').hasMatch(p.text)) continue;
      if (lead(p) < dayEdge - slack || cross(p) < timeEdge - slack) continue;
      (columns[dayAt(p)] ??= []).add(p);
    }

    // When a row runs out: its own range end, the next label, or an hour.
    int rowEnd(FoundText m) {
      final own = _labelMinutes(m.text);
      if (own.length > 1) return own[1];
      final at = marks.indexWhere((x) => identical(x.$1, m));
      return at + 1 < marks.length ? first(marks[at + 1].$1) : first(m) + 60;
    }

    // Cells, column by column: lines one under the other with no more than
    // a small gap.
    final gapLimit = line * 0.8;
    final cellsByDay = <String, List<List<FoundText>>>{};
    for (final MapEntry(key: day, value: lines) in columns.entries) {
      lines.sort((a, b) => lead(a).compareTo(lead(b)));
      final cells = cellsByDay[day] = [];
      for (final l in lines) {
        final cell = cells.isEmpty ? null : cells.last;
        final bottom = cell?.map(tail).reduce((a, b) => a > b ? a : b);
        if (cell != null && lead(l) - bottom! <= gapLimit) {
          cell.add(l);
        } else {
          cells.add([l]);
        }
      }
    }
    double topOf(List<FoundText> c) =>
        c.map(lead).reduce((a, b) => a < b ? a : b);

    // How tall a row is, and how long; and where the labels sit in their
    // rows (at the top, or in the middle), learnt from the cells: each
    // label is moved up to its row's top, where the cells start.
    double median(List<double> v) => (v..sort())[v.length ~/ 2];
    var rowPx = 0.0, rowMin = 60.0, shift = 0.0;
    if (labelled) {
      rowPx = median([
        for (var i = 1; i < starts.length; i++)
          lead(starts[i]) - lead(starts[i - 1]),
      ]);
      rowMin = median([
        for (var i = 1; i < starts.length; i++)
          (first(starts[i]) - first(starts[i - 1])).toDouble(),
      ]);
      final deltas = <double>[];
      for (final cells in cellsByDay.values) {
        for (final c in cells) {
          final top = topOf(c);
          var best = double.infinity;
          for (final s in starts) {
            final d = lead(s) - top;
            if (d.abs() < best.abs()) best = d;
          }
          if (best.abs() < rowPx * 0.6) deltas.add(best);
        }
      }
      if (deltas.isNotEmpty) shift = median(deltas);
    }
    double at((FoundText, bool) m) => lead(m.$1) - shift;

    final out = <FoundText, String>{};
    for (final MapEntry(key: day, value: cells) in cellsByDay.entries) {
      for (final (index, cell) in cells.indexed) {
        final top = topOf(cell);
        var bottom = cell.map(tail).reduce((a, b) => a > b ? a : b);
        int? start, end;
        // A class that says its own time ("8:00-10:00") is taken at its word.
        final text = [
          for (final l in [...cell]..sort((a, b) => lead(a).compareTo(lead(b))))
            l.text,
        ].join(' ');
        if (rangeIn(text) case (final s, final e)) {
          start = s;
          end = e;
        } else if (labelled) {
          // A coloured box may reach further down than its text: a class
          // over several rows. The photo says where the colour stops.
          if (across && edge != null) {
            final left = cell
                .map((l) => l.left)
                .reduce((a, b) => a < b ? a : b);
            final limit = index + 1 < cells.length
                ? topOf(cells[index + 1])
                : marks.map((m) => tail(m.$1)).reduce((a, b) => a > b ? a : b) +
                      rowPx;
            if (edge(left - 2, top, limit) case final reach?
                when reach > bottom + slack) {
              bottom = reach;
            }
          }
          // Starts at the last label at or above its top: a row start, or
          // the end of the row above.
          // An end label counts only when it is clearly after the last start
          // (a start and its end side by side are one row).
          (FoundText, bool)? lastStart, lastEnd;
          for (final m in marks) {
            if (at(m) > top + slack) continue;
            if (m.$2) {
              lastEnd = m;
            } else {
              lastStart = m;
            }
          }
          final from =
              lastEnd != null &&
                  (lastStart == null || at(lastEnd) > at(lastStart) + slack)
              ? lastEnd
              : lastStart;
          if (from == null) continue;
          start = first(from.$1);
          // A row whose label the phone missed: count the rows between.
          if (!from.$2 && rowPx > 0) {
            final rows = ((top - at(from)) / rowPx).round();
            if (rows > 0) start += rows * rowMin.round();
          }
          // Ends at the last label inside it (a row end, or a row start it
          // reaches into), else at the next label below it.
          final inside = [
            for (final m in marks)
              if (at(m) > top + slack && at(m) < bottom - slack) m,
          ];
          if (inside.isNotEmpty) {
            final m = inside.last;
            end = m.$2 ? first(m.$1) : rowEnd(m.$1);
          } else {
            final next = [
              for (final m in marks)
                if (at(m) >= bottom - slack) m,
            ];
            end = next.isNotEmpty
                ? first(next.first.$1)
                : (from.$2 ? start + rowMin.round() : rowEnd(from.$1));
            // The next label is rows away (missed ones between): a class
            // as long as the rows it covers.
            if (next.isNotEmpty && rowPx > 0) {
              final rows = ((bottom - top) / rowPx).ceil().clamp(1, 24);
              final byRows = start + rows * rowMin.round();
              if (byRows < end) end = byRows;
            }
          }
        }
        if (start == null || end == null) continue;
        // Never longer than the rows its box covers: a one-hour cell stays
        // one hour, whatever a misread label further down says.
        if (labelled && rowPx > 0 && rangeIn(text) == null) {
          final rows = ((bottom - top) / rowPx).ceil().clamp(1, 24);
          final most = start + rows * rowMin.round();
          if (end > most) end = most;
        }
        if (end <= start) end = start + 60;
        final key = '$day, ${_hhmm(start)}-${_hhmm(end)}';
        for (final l in cell) {
          out[l] = key;
        }
      }
    }
    return out;
  }

  /// A time range written in a text, "8:00-10:00", "0800 - 1000",
  /// "2pm to 4pm", as minutes; null when there is none. Numbers that are
  /// part of a code or room ("R230-231") do not count.
  static (int, int)? rangeIn(String text) {
    final m = RegExp(
      r'(?<![A-Za-z\d])(\d{1,2}(?:[:.]\d{2})?\s*(?:[ap]\.?m\.?)?|\d{4})'
      r'\s*(?:-|–|—|to)\s*'
      r'(\d{1,2}(?:[:.]\d{2})?\s*(?:[ap]\.?m\.?)?|\d{4})(?![\d])',
      caseSensitive: false,
    ).firstMatch(text);
    if (m == null) return null;
    bool clear(String t) =>
        t.contains(':') ||
        t.contains('.') ||
        RegExp(r'[ap]', caseSensitive: false).hasMatch(t) ||
        RegExp(r'^\d{4}$').hasMatch(t.trim());
    final ampm = RegExp(r'[ap]', caseSensitive: false);
    // "1 - 3pm": a bare first hour is fine when the second says am or pm.
    final firstOk =
        clear(m[1]!) ||
        (ampm.hasMatch(m[2]!) && RegExp(r'^\d{1,2}\s*$').hasMatch(m[1]!));
    if (!firstOk || !clear(m[2]!)) return null;
    int? minutes(String t) {
      final c = _clock.firstMatch(t.trim());
      return c == null ? null : _minutes(c);
    }

    var a = minutes(m[1]!), b = minutes(m[2]!);
    if (a == null || b == null) return null;
    // "1 - 3pm": the first takes the second's afternoon.
    final pm = RegExp(r'p', caseSensitive: false);
    if (pm.hasMatch(m[2]!) &&
        !RegExp(r'[ap]', caseSensitive: false).hasMatch(m[1]!) &&
        a < 12 * 60 &&
        a + 12 * 60 < b) {
      a += 12 * 60;
    }
    if (b <= a) return null;
    return (a, b);
  }

  /// A timetable written as a list, one class a line ("Monday 8:00-10:00
  /// EEE3013 Embedded Systems Dr. Irene"), or under day headings. Each line
  /// with a time range becomes a cell: day, start, end and the rest.
  static List<(String, int, int, String)> listCells(List<FoundText> pieces) {
    final sorted = [
      for (final p in pieces)
        if (p.text.trim().isNotEmpty) p,
    ]..sort((a, b) => (a.top + a.bottom).compareTo(b.top + b.bottom));
    // Lines of text: pieces side by side at the same height.
    final rows = <List<FoundText>>[];
    for (final p in sorted) {
      final row = rows.isEmpty ? null : rows.last;
      final h = p.bottom - p.top;
      if (row != null &&
          ((row.first.top + row.first.bottom) / 2 - (p.top + p.bottom) / 2)
                  .abs() <
              h * 0.5) {
        row.add(p);
      } else {
        rows.add([p]);
      }
    }
    final out = <(String, int, int, String)>[];
    String? day;
    for (final row in rows) {
      row.sort((a, b) => a.left.compareTo(b.left));
      String? rowDay;
      final words = <String>[];
      for (final p in row) {
        final d = dayOf(p.text);
        if (d != null && rowDay == null) {
          rowDay = d;
          // "Monday 8:00-10:00 ..." in one piece: keep what follows the day.
          final rest = p.text.trim().replaceFirst(RegExp(r'^\S+\s*'), '');
          if (rest.isNotEmpty && rangeIn(rest) != null) words.add(rest);
        } else {
          words.add(p.text.trim());
        }
      }
      if (rowDay != null) day = rowDay;
      final text = words.join(' / ');
      final range = rangeIn(text);
      if (range == null || day == null) continue;
      final rest = text
          .replaceFirst(
            RegExp(
              r'(?<![A-Za-z\d])(\d{1,2}(?:[:.]\d{2})?\s*(?:[ap]\.?m\.?)?|\d{4})'
              r'\s*(?:-|–|—|to)\s*'
              r'(\d{1,2}(?:[:.]\d{2})?\s*(?:[ap]\.?m\.?)?|\d{4})',
              caseSensitive: false,
            ),
            '',
          )
          .replaceAll(RegExp(r'(\s*/\s*)+'), ' / ')
          .replaceAll(RegExp(r'^\s*/\s*|\s*/\s*$'), '')
          .trim();
      out.add((day, range.$1, range.$2, rest));
    }
    return out;
  }

  /// Lines stacked right under each other in one cell (code, subject,
  /// lecturer, room) become one piece, " / " between them: fewer lines to
  /// send, and each class is one piece to place. Lines are joined when they
  /// overlap across by at least half the narrower one and the gap between
  /// them is under half a line.
  static List<FoundText> mergeCells(List<FoundText> pieces) {
    final rest = [...pieces]..sort((a, b) => a.top.compareTo(b.top));
    final out = <FoundText>[];
    while (rest.isNotEmpty) {
      var cell = rest.removeAt(0);
      var joined = true;
      while (joined) {
        joined = false;
        for (var i = 0; i < rest.length; i++) {
          final next = rest[i];
          final lineHeight = (next.bottom - next.top).abs();
          final gap = next.top - cell.bottom;
          if (gap < -lineHeight * 0.3 || gap > lineHeight * 0.5) continue;
          final overlap =
              (next.right < cell.right ? next.right : cell.right) -
              (next.left > cell.left ? next.left : cell.left);
          final narrower = (next.right - next.left) < (cell.right - cell.left)
              ? next.right - next.left
              : cell.right - cell.left;
          if (narrower <= 0 || overlap < narrower * 0.5) continue;
          cell = FoundText(
            '${cell.text.trim()} / ${next.text.trim()}',
            cell.left < next.left ? cell.left : next.left,
            cell.top,
            cell.right > next.right ? cell.right : next.right,
            next.bottom > cell.bottom ? next.bottom : cell.bottom,
          );
          rest.removeAt(i);
          joined = true;
          break;
        }
      }
      out.add(cell);
    }
    return out;
  }

  static const _fullDay = {
    'Mon': 'Monday',
    'Tue': 'Tuesday',
    'Wed': 'Wednesday',
    'Thu': 'Thursday',
    'Fri': 'Friday',
    'Sat': 'Saturday',
    'Sun': 'Sunday',
  };

  /// The class cells the program found on the grid: day ("Monday"), start,
  /// end ("08:00") and the cell's text, its lines joined by " / ". Empty
  /// when no day and time labels were found.
  static List<(String, String, String, String)> cellsOf(
    List<FoundText> pieces, {
    CellEdge? edge,
  }) {
    final raw = [
      for (final p in pieces)
        if (p.text.trim().isNotEmpty) p,
    ];
    final placed = gridHints(raw, edge: edge);
    final cells = <String, List<FoundText>>{};
    for (final p in raw) {
      if (placed[p] case final key?) (cells[key] ??= []).add(p);
    }
    final out = <(String, String, String, String)>[];
    for (final MapEntry(:key, :value) in cells.entries) {
      final m = RegExp(r'^(\w+), (\d\d:\d\d)-(\d\d:\d\d)$').firstMatch(key);
      if (m == null) continue;
      out.add((_fullDay[m[1]] ?? m[1]!, m[2]!, m[3]!, _join(value).text));
    }
    if (out.isNotEmpty) return out;
    // Not a grid: perhaps a list, one class a line.
    return [
      for (final (day, start, end, text) in listCells(raw))
        (_fullDay[day] ?? day, _hhmm(start), _hhmm(end), text),
    ];
  }

  /// What the language model is asked about the cells' texts: only to read
  /// them. Where and when each cell is, the program already knows.
  static String cellsPrompt(List<String> texts) => '''
Each line below is the text of one class cell from a university timetable, read from a photo by OCR, so it may have small reading slips. Lines of the cell are joined with " / ".

For each one give: course code, subject, lecturer, group, weeks.
Answer with JSON only, one list per cell, in this form:
{"cells":[["T1","EEE3013","Embedded Systems","Dr. Irene","ES-3A","all"]]}
- code: the course code (letters then digits, like EEE3013); fix obvious OCR slips (O for 0, l for 1). "" when there is none.
- subject: the course name. lecturer: a person's name, else "". group: a class group like ES-3A, else "" (never the room).
- weeks: "odd" when marked for odd weeks only ("Odd Week", "ganjil"), "even" for even weeks only ("Even Week", "genap"), else "all".
- Leave out counts like "(14 Times)" and rooms. Never invent a name.

${[for (final (i, t) in texts.indexed) 'T${i + 1}: $t'].join('\n')}''';

  /// The answer to [cellsPrompt]: text number (0 based) to code, subject,
  /// lecturer, group, weeks.
  static Map<int, List<String>> parseCellsAnswer(String answer) {
    final json = jsonInAnswer(answer);
    final cells = json is Map ? json['cells'] : null;
    if (cells is! List) throw const FormatException('No cells.');
    String cell(Object? v) => v == null ? '' : '$v'.trim();
    final out = <int, List<String>>{};
    for (final c in cells) {
      if (c is! List || c.isEmpty) continue;
      final id = int.tryParse(cell(c.first).replaceAll(RegExp(r'\D'), ''));
      if (id == null) continue;
      out[id - 1] = [for (var i = 1; i <= 5; i++) cell(c.elementAtOrNull(i))];
    }
    return out;
  }

  static final _code = RegExp(r'^[A-Za-z]{2,6}\s?\d{3,5}[A-Za-z]?$');
  static final _count = RegExp(r'^\(?\s*\d+\s*times?\b', caseSensitive: false);

  /// A cell read by the program alone, when the AI is not there or missed
  /// it: code, subject, lecturer, group, weeks. Timetables list a cell as
  /// code, subject, lecturer, room, so that is the guess.
  static List<String> guessCell(String text) {
    final parts = [
      for (final p in text.split(' / '))
        if (p.trim().isNotEmpty) p.trim(),
    ];
    var code = '';
    final rest = <String>[];
    for (final part in parts) {
      if (code.isEmpty && _code.hasMatch(part)) {
        code = part.replaceAll(' ', '').toUpperCase();
      } else if (!_count.hasMatch(part)) {
        rest.add(part);
      }
    }
    return [
      code,
      rest.elementAtOrNull(0) ?? '',
      rest.elementAtOrNull(1) ?? '',
      '',
      WeekPattern.parse(text).code,
    ];
  }

  /// Reads a timetable from the text found in a photo. When the grid can be
  /// placed, the program sets every day and time and [ask] (the AI) only
  /// reads each different cell text once; a text it misses, or every text
  /// when its answer cannot be read, the program reads itself. Without a
  /// grid, the AI is given the whole layout.
  static Future<PhotoTimetable> read(
    List<FoundText> pieces,
    Future<String> Function(String prompt) ask, {
    CellEdge? edge,
  }) async {
    final cells = cellsOf(pieces, edge: edge);
    if (cells.isEmpty) {
      return parseAnswer(await ask(prompt(describeLayout(pieces))));
    }
    final texts = <String>[];
    for (final (_, _, _, text) in cells) {
      if (!texts.contains(text)) texts.add(text);
    }
    Map<int, List<String>> found = const {};
    String? note;
    try {
      found = parseCellsAnswer(await ask(cellsPrompt(texts)));
    } on FormatException {
      note =
          'The AI answer could not be read, so the app read the cells '
          'itself. Check each class.';
    }
    final rows = <List<String>>[];
    for (final (day, start, end, text) in cells) {
      final f = found[texts.indexOf(text)] ?? guessCell(text);
      rows.add([
        day,
        start,
        end,
        f[1],
        f[2],
        f[3],
        f[0].toUpperCase(),
        switch (WeekPattern.parse(f[4])) {
          WeekPattern.every => '',
          final w => w.code,
        },
      ]);
    }
    return PhotoTimetable(joinRows(rows), note);
  }

  /// What looks wrong with each row (day, start, end, subject, lecturer,
  /// group, code, weeks) and should be checked against the photo, or null:
  /// two classes at once, a very short or very long class, no course code.
  /// These do not stop the import; a person decides.
  static List<String?> warnings(List<List<String>> rows) {
    int? minutes(String t) {
      final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(t.trim());
      return m == null ? null : int.parse(m[1]!) * 60 + int.parse(m[2]!);
    }

    String name(List<String> r) =>
        r.length > 6 && r[6].isNotEmpty ? r[6] : r[3];
    bool sameWeeks(List<String> a, List<String> b) {
      final x = WeekPattern.parse(a.elementAtOrNull(7));
      final y = WeekPattern.parse(b.elementAtOrNull(7));
      return x == WeekPattern.every || y == WeekPattern.every || x == y;
    }

    return [
      for (final (i, r) in rows.indexed)
        () {
          final start = minutes(r[1]), end = minutes(r[2]);
          if (start != null && end != null) {
            for (final (j, o) in rows.indexed) {
              if (i == j || o[0].toLowerCase() != r[0].toLowerCase()) continue;
              final s2 = minutes(o[1]), e2 = minutes(o[2]);
              if (s2 == null || e2 == null) continue;
              if (start < e2 && s2 < end && sameWeeks(r, o)) {
                return 'At the same time as ${name(o)}.';
              }
            }
            if (end - start < 30) return 'Very short: check the times.';
            if (end - start > 360) return 'Over 6 hours: check the times.';
          }
          if (r.length > 6 && r[6].isEmpty) return 'No course code found.';
          return null;
        }(),
    ];
  }

  /// What the language model is asked. The answer must be JSON only.
  static String prompt(String layout) => '''
You read a university laboratory's weekly timetable. Below is the text found in a photo of it, one piece per line as "xA-B yC-D text": its position, x from 0 (left) to 1000 (right) and y from 0 (top) to 1000 (bottom). Lines of one cell are already joined with " / ".

Work out every class. A timetable is usually a grid: days down one side and times across the top, or the other way round.
- Day: the day label whose row (or column) the class sits in.
- Times: compare the class text's x range (or y range) with the time labels. Each time label marks the start of a slot that lasts until the next label; the last slot is as long as the one before it. A class starts at the first slot its range overlaps and ends at the end of the last slot it overlaps. Example: labels 09:00, 10:00, 11:00, 12:00 and a class reaching into the 12:00 slot ends at 13:00.
- Text in a class piece after " / " (lecturer, group, room) belongs to that class.
- A piece ending in [DAY, HH:MM-HH:MM] was already placed by the program: that is its day column (or row) and its times. Use them as given.
- Time labels may be written like "0800", "08:00", "8am" or as a range "0800 / 0900" (that row runs from 08:00 to 09:00).
- Many timetables repeat the same class in every hour it lasts, one cell per hour row. List every one of those cells as its own class with that row's times; they are joined afterwards. Never keep only the first hour.
- Look at every day column or row, including the last ones on the right or at the bottom, and list every class you find.
- weeks: "odd" when the class is marked as held in odd weeks only (for example "Odd week", "Minggu ganjil", "W1,3,5,7"), "even" when marked for even weeks only ("Even week", "Minggu genap", "W2,4,6"), else "all".

Answer with JSON only, in exactly this form, one list per class in this order: day, start, end, code, subject, lecturer, group, weeks.
{"classes":[["Monday","09:00","11:00","EEE3013","Embedded Systems","Dr. Irene","ES-3A","all"]],"note":""}

Rules:
- day is the full English day name.
- code is the course code (letters and digits like EEE3013) when shown, else "". Keep it out of subject.
- start and end are 24-hour HH:MM.
- lecturer and group are "" when the timetable does not show them. Never invent a name.
- Leave out anything that is not a class (titles, breaks, lunch, legends).
- note says briefly in English what you were unsure of, or is "".

Text found:
$layout''';

  /// The model's answer as rows. Missing fields become empty cells, which
  /// the CSV check then reports, so nothing is silently dropped.
  static PhotoTimetable parseAnswer(String answer) {
    final json = jsonInAnswer(answer);
    if (json is! Map) {
      throw const FormatException('The answer was not a JSON object.');
    }
    String cell(Object? v) => v == null ? '' : '$v'.trim();
    final classes = json['classes'];
    String weeks(Object? v) => switch (WeekPattern.parse(cell(v))) {
      WeekPattern.every => '',
      final w => w.code,
    };
    final rows = <List<String>>[
      if (classes is List)
        for (final c in classes)
          if (c is Map)
            [
              cell(c['day']),
              cell(c['start']),
              cell(c['end']),
              cell(c['subject']),
              cell(c['lecturer']),
              cell(c['group']),
              cell(c['code']).toUpperCase(),
              weeks(c['weeks']),
            ]
          // The short form asked for: day, start, end, code, subject,
          // lecturer, group, weeks.
          else if (c is List)
            [
              cell(c.elementAtOrNull(0)),
              cell(c.elementAtOrNull(1)),
              cell(c.elementAtOrNull(2)),
              cell(c.elementAtOrNull(4)),
              cell(c.elementAtOrNull(5)),
              cell(c.elementAtOrNull(6)),
              cell(c.elementAtOrNull(3)).toUpperCase(),
              weeks(c.elementAtOrNull(7)),
            ],
    ];
    final note = cell(json['note']);
    return PhotoTimetable(joinRows(rows), note.isEmpty ? null : note);
  }

  /// One class, not three: the same course on the same day in back-to-back
  /// slots (as a timetable with one cell per hour shows it) becomes one row
  /// from the first start to the last end. Rows are day, start, end,
  /// subject, lecturer, group, code.
  static List<List<String>> joinRows(List<List<String>> rows) {
    int? minutes(String t) {
      final m = RegExp(r'^(\d{1,2}):?(\d{2})$').firstMatch(t.trim());
      if (m == null) return null;
      return int.parse(m[1]!) * 60 + int.parse(m[2]!);
    }

    String key(List<String> r) =>
        '${r[0].toLowerCase()}|${(r[6].isNotEmpty ? r[6] : r[3]).toLowerCase()}'
        '|${r.length > 7 ? r[7] : ''}';
    final sorted = [...rows]
      ..sort((a, b) {
        final byKey = key(a).compareTo(key(b));
        if (byKey != 0) return byKey;
        return (minutes(a[1]) ?? 0).compareTo(minutes(b[1]) ?? 0);
      });
    final out = <List<String>>[];
    for (final r in sorted) {
      final last = out.isEmpty ? null : out.last;
      final lastEnd = last == null ? null : minutes(last[2]);
      final start = minutes(r[1]);
      // Back to back, or a few minutes apart (a short break between hours).
      if (last != null &&
          key(last) == key(r) &&
          lastEnd != null &&
          start != null &&
          start >= lastEnd - 5 &&
          start <= lastEnd + 15) {
        final end = minutes(r[2]);
        if (end != null && end > lastEnd) last[2] = r[2];
        for (final i in [3, 4, 5]) {
          if (last[i].isEmpty) last[i] = r[i];
        }
        continue;
      }
      out.add([...r]);
    }
    // Back in the order read: by day as found, then by time.
    final dayOrder = <String>[];
    for (final r in rows) {
      final d = r[0].toLowerCase();
      if (!dayOrder.contains(d)) dayOrder.add(d);
    }
    out.sort((a, b) {
      final byDay = dayOrder
          .indexOf(a[0].toLowerCase())
          .compareTo(dayOrder.indexOf(b[0].toLowerCase()));
      if (byDay != 0) return byDay;
      return (minutes(a[1]) ?? 0).compareTo(minutes(b[1]) ?? 0);
    });
    return out;
  }
}
