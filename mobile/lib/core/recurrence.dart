/// Fechas de reglas recurrentes sobre "YYYY-MM-DD" (port de `recurrence.ts`), con aritmética en UTC.
class Schedule {
  const Schedule({required this.frequency, required this.interval, required this.dayOfMonth, required this.startDate, required this.endDate});
  final String frequency; // DAILY | WEEKLY | MONTHLY | YEARLY
  final int interval;
  final int? dayOfMonth;
  final String startDate;
  final String? endDate;

  @override
  bool operator ==(Object other) => other is Schedule && other.frequency == frequency && other.interval == interval && other.dayOfMonth == dayOfMonth && other.startDate == startDate && other.endDate == endDate;
  @override
  int get hashCode => Object.hash(frequency, interval, dayOfMonth, startDate, endDate);
}

(int, int, int) _parse(String iso) {
  final p = iso.split('-').map(int.parse).toList();
  return (p[0], p[1], p[2]);
}

String _fmt(int y, int m, int d) => '${y.toString().padLeft(4, '0')}-${m.toString().padLeft(2, '0')}-${d.toString().padLeft(2, '0')}';
int _daysIn(int y, int m) => DateTime.utc(y, m + 1, 0).day;

String _addDays(String iso, int days) {
  final (y, m, d) = _parse(iso);
  final t = DateTime.utc(y, m, d + days);
  return _fmt(t.year, t.month, t.day);
}

(int, int) _shift(int y, int m, int delta) {
  final total = y * 12 + (m - 1) + delta;
  return (total ~/ 12, total % 12 + 1);
}

String firstOccurrence(Schedule r) {
  if (r.frequency != 'MONTHLY' || r.dayOfMonth == null) return r.startDate;
  final (y, m, d) = _parse(r.startDate);
  final thisMonth = r.dayOfMonth! < _daysIn(y, m) ? r.dayOfMonth! : _daysIn(y, m);
  if (thisMonth >= d) return _fmt(y, m, thisMonth);
  final (ny, nm) = _shift(y, m, 1);
  return _fmt(ny, nm, r.dayOfMonth! < _daysIn(ny, nm) ? r.dayOfMonth! : _daysIn(ny, nm));
}

String nextOccurrence(Schedule r, String date) {
  final (y, m, _) = _parse(date);
  switch (r.frequency) {
    case 'DAILY':
      return _addDays(date, r.interval);
    case 'WEEKLY':
      return _addDays(date, 7 * r.interval);
    case 'MONTHLY':
      final (ny, nm) = _shift(y, m, r.interval);
      final day = r.dayOfMonth ?? _parse(r.startDate).$3;
      return _fmt(ny, nm, day < _daysIn(ny, nm) ? day : _daysIn(ny, nm));
    default:
      final (_, sm, sd) = _parse(r.startDate);
      final year = y + r.interval;
      return _fmt(year, sm, sd < _daysIn(year, sm) ? sd : _daysIn(year, sm));
  }
}

class Due {
  const Due(this.dates, this.next, this.finished);
  final List<String> dates;
  final String next;
  final bool finished;
}

/// Ocurrencias vencidas desde [nextRunOn] hasta [today] (con tope para no explotar tras años sin abrir).
Due dueOccurrences(Schedule r, String nextRunOn, String today, {int max = 24}) {
  final dates = <String>[];
  var cursor = nextRunOn;
  while (cursor.compareTo(today) <= 0 && (r.endDate == null || cursor.compareTo(r.endDate!) <= 0) && dates.length < max) {
    dates.add(cursor);
    cursor = nextOccurrence(r, cursor);
  }
  return Due(dates, cursor, r.endDate != null && cursor.compareTo(r.endDate!) > 0);
}

/// Primera ocurrencia en o después de [date].
String firstOnOrAfter(Schedule r, String date) {
  var d = firstOccurrence(r);
  for (var i = 0; d.compareTo(date) < 0 && i < 5000; i++) {
    d = nextOccurrence(r, d);
  }
  return d;
}
