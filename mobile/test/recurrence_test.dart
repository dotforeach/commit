import 'package:commit_mobile/core/recurrence.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const monthly31 = Schedule(frequency: 'MONTHLY', interval: 1, dayOfMonth: 31, startDate: '2026-01-31', endDate: null);

  test('mensual el 31: cae el último día de meses cortos y vuelve al 31', () {
    expect(nextOccurrence(monthly31, '2026-01-31'), '2026-02-28');
    expect(nextOccurrence(monthly31, '2026-02-28'), '2026-03-31');
    expect(nextOccurrence(monthly31, '2026-03-31'), '2026-04-30');
  });

  test('primera ocurrencia mensual: este mes si el día aún no pasó, si no el siguiente', () {
    const r = Schedule(frequency: 'MONTHLY', interval: 1, dayOfMonth: 5, startDate: '2026-03-10', endDate: null);
    expect(firstOccurrence(r), '2026-04-05');
    expect(firstOccurrence(const Schedule(frequency: 'MONTHLY', interval: 1, dayOfMonth: 15, startDate: '2026-03-10', endDate: null)), '2026-03-15');
  });

  test('semanal, diaria y anual (29 de febrero)', () {
    expect(nextOccurrence(const Schedule(frequency: 'WEEKLY', interval: 2, dayOfMonth: null, startDate: '2026-12-28', endDate: null), '2026-12-28'), '2027-01-11');
    expect(nextOccurrence(const Schedule(frequency: 'DAILY', interval: 3, dayOfMonth: null, startDate: '2026-02-27', endDate: null), '2026-02-27'), '2026-03-02');
    const y = Schedule(frequency: 'YEARLY', interval: 1, dayOfMonth: null, startDate: '2024-02-29', endDate: null);
    expect(nextOccurrence(y, '2024-02-29'), '2025-02-28');
    expect(nextOccurrence(y, '2027-02-28'), '2028-02-29');
  });

  test('vencidas hasta hoy, tope y fin de la regla', () {
    final due = dueOccurrences(monthly31, '2026-01-31', '2026-03-31');
    expect(due.dates, ['2026-01-31', '2026-02-28', '2026-03-31']);
    expect(due.next, '2026-04-30');
    expect(due.finished, false);
    const ended = Schedule(frequency: 'MONTHLY', interval: 1, dayOfMonth: 31, startDate: '2026-01-31', endDate: '2026-02-28');
    final d2 = dueOccurrences(ended, '2026-01-31', '2026-06-01');
    expect(d2.dates, ['2026-01-31', '2026-02-28']);
    expect(d2.finished, true);
    expect(dueOccurrences(const Schedule(frequency: 'DAILY', interval: 1, dayOfMonth: null, startDate: '2020-01-01', endDate: null), '2020-01-01', '2026-01-01').dates.length, 24);
  });

  test('al cambiar el calendario se retoma desde hoy', () {
    expect(firstOnOrAfter(monthly31, '2026-03-01'), '2026-03-31');
  });
}
