import 'package:flutter_test/flutter_test.dart';
import 'package:lab_monitoring_system/logic/holiday_import.dart';
import 'package:lab_monitoring_system/models/lab_records.dart';

const _ics = r'''BEGIN:VCALENDAR
BEGIN:VEVENT
DTSTART;VALUE=DATE:20261225
DTEND;VALUE=DATE:20261226
DESCRIPTION:Public holiday
SUMMARY:Christmas Day
END:VEVENT
BEGIN:VEVENT
DTSTART;VALUE=DATE:20261211
DTEND;VALUE=DATE:20261212
DESCRIPTION:Public holiday in Kuala Lumpur\, Labuan\, Putrajaya\, Selang
 or
SUMMARY:Sultan of Selangor's Birthday
END:VEVENT
BEGIN:VEVENT
DTSTART;VALUE=DATE:20260214
DTEND;VALUE=DATE:20260215
DESCRIPTION:Observance\nTo hide observances\, go to Google Calendar Setting
 s > Holidays in Malaysia
SUMMARY:Valentine's Day
END:VEVENT
BEGIN:VEVENT
DTSTART;VALUE=DATE:20270320
DTEND;VALUE=DATE:20270322
DESCRIPTION:Public holiday\nDate is tentative and may change.
SUMMARY:Hari Raya Puasa
END:VEVENT
END:VCALENDAR
''';

void main() {
  group('Google holiday calendar', () {
    test('national days picked, observances left out, last day kept', () {
      final drafts = HolidayImport.fromIcs(_ics);
      expect(drafts.map((d) => d.name), [
        "Sultan of Selangor's Birthday",
        'Christmas Day',
        'Hari Raya Puasa',
      ]);
      final christmas = drafts[1];
      expect(
        (christmas.from, christmas.to, christmas.picked),
        ('2026-12-25', '2026-12-25', true),
      );
      final raya = drafts[2];
      expect((raya.from, raya.to), ('2027-03-20', '2027-03-21'));
      expect(raya.note, 'Date may change');
    });

    test('a state holiday is picked only for that state', () {
      final none = HolidayImport.fromIcs(_ics).first;
      expect(none.picked, isFalse);
      expect(none.states, contains('Selangor'));
      expect(none.note, startsWith('Only in Kuala Lumpur'));
      final selangor = HolidayImport.fromIcs(_ics, state: 'Selangor').first;
      expect(selangor.picked, isTrue);
    });
  });

  test('what Google adds is left out, so every name can be saved', () {
    String event(String name) =>
        'BEGIN:VEVENT\r\nDTSTART;VALUE=DATE:20270207\r\n'
        'DTEND;VALUE=DATE:20270208\r\n'
        'DESCRIPTION:Public holiday in Johor\r\n'
        'SUMMARY:$name\r\nEND:VEVENT\r\n';
    final days = HolidayImport.fromIcs(
      event('Second Day of Chinese New Year (regional holiday)') +
          event('Hari Raya Haji (Day 2) (regional holiday) (tentative)') +
          event('x' * 60),
      state: 'Johor',
    );
    expect(
      [for (final d in days) d.name],
      unorderedEquals([
        'Second Day of Chinese New Year',
        'Hari Raya Haji (Day 2)',
        'x' * Holiday.maxName,
      ]),
    );
    expect(
      days.firstWhere((d) => d.name.startsWith('Hari')).note,
      'Only in Johor · Date may change',
    );
  });

  group('A file of closed days', () {
    test('dates written many ways; one day when the last is empty', () {
      final (drafts, problems) = HolidayImport.fromTable([
        ['name', 'from', 'to'],
        ['Christmas', '25/12/2026', ''],
        ['Break', '18 Jan 2027', 'Jan 24, 2027'],
        ['Excel', '2027-02-01 00:00:00.000', '2027-02-02'],
        ['Bad', '31/02/2027', ''],
        ['Backwards', '2027-03-05', '2027-03-01'],
      ]);
      expect(drafts.map((d) => (d.name, d.from, d.to)), [
        ('Christmas', '2026-12-25', '2026-12-25'),
        ('Break', '2027-01-18', '2027-01-24'),
        ('Excel', '2027-02-01', '2027-02-02'),
      ]);
      expect(problems.length, 2);
    });

    test('an AI answer becomes days the same way', () {
      final drafts = HolidayImport.parseAnswer(
        'Here: {"holidays":[{"name":"Deepavali","from":"2026-11-08","to":""}]}',
      );
      expect(drafts.single.to, '2026-11-08');
    });
  });
}
