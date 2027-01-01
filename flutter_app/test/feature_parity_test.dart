import 'dart:convert';

import 'package:atomic_habit/api.dart';
import 'package:atomic_habit/analytics.dart';
import 'package:atomic_habit/coach.dart';
import 'package:atomic_habit/device_services.dart';
import 'package:atomic_habit/models.dart';
import 'package:atomic_habit/spreadsheet.dart';
import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('native API base URL is an HTTPS origin', () {
    expect(
      CloudflareApi(
        baseUri: Uri.parse(CloudflareApi.stagingOrigin),
      ).baseUri.origin,
      CloudflareApi.stagingOrigin,
    );
    expect(
      CloudflareApi(baseUri: Uri.parse(CloudflareApi.stagingOrigin)).isStaging,
      isTrue,
    );
    expect(
      CloudflareApi(
        baseUri: Uri.parse('https://tracker.example.com'),
      ).isStaging,
      isFalse,
    );
    expect(
      () => CloudflareApi(baseUri: Uri.parse('http://staging.example.dev')),
      throwsArgumentError,
    );
    expect(
      () =>
          CloudflareApi(baseUri: Uri.parse('https://staging.example.dev/api')),
      throwsArgumentError,
    );
  });

  test('CSV import maps quoted task fields and ISO dates', () {
    final rows = SpreadsheetImport.parse(
      'tasks.csv',
      utf8.encode(
        'Title,Project,Due Date,Notes\r\n'
        '"Read, chapter 1",Study,2027-04-04,"Page 1, chapter 2"\r\n',
      ),
    );

    expect(rows, [
      {
        'row': 2,
        'data': {
          'title': 'Read, chapter 1',
          'project': 'Study',
          'due_at': '2027-04-04T00:00',
          'notes': 'Page 1, chapter 2',
        },
      },
    ]);
  });

  test('CSV import rejects malformed quoting and unsupported formats', () {
    expect(
      () => SpreadsheetImport.parse('tasks.csv', utf8.encode('Title\n"open')),
      throwsFormatException,
    );
    expect(
      () => SpreadsheetImport.parse('tasks.txt', utf8.encode('Title\nRead')),
      throwsFormatException,
    );
  });

  test('XLSX import prefers the Tasks sheet and parses date cells', () {
    final workbook = Excel.createExcel();
    workbook['Tasks'].appendRow([
      TextCellValue('Title'),
      TextCellValue('Due Date'),
    ]);
    workbook['Tasks'].appendRow([
      TextCellValue('Read'),
      DateCellValue(year: 2027, month: 4, day: 4),
    ]);

    final rows = SpreadsheetImport.parse('tasks.xlsx', workbook.encode()!);
    expect(rows.single['data'], {
      'title': 'Read',
      'due_at': '2027-04-04T00:00',
    });
  });

  test('coach requires explicit mark status and parses scheduled time', () {
    final data = TrackerState({
      'tasks': [
        {'id': 'read', 'title': 'Read', 'status': 'done', 'updated_at': 'r1'},
      ],
    });

    expect(proposeCoach('mark task Read', data), isNull);
    final proposal = proposeCoach('mark task Read as pending', data);
    expect(proposal?.body['status'], 'pending');
    expect(coachDate('2027-04-04 at 8pm'), '2027-04-04T20:00');
    expect(coachDate('2027-04-04 at 13pm'), isNull);
  });

  test('completion chart uses India month boundaries and six-month window', () {
    final data = TrackerState({
      'tasks': [
        {'completed_at': '2027-01-31T20:00:00Z'},
        {'completed_at': '2026-08-31T17:00:00Z'},
      ],
    });

    final months = completedByMonth(data, DateTime.utc(2027, 1, 31, 20));
    expect(months.map((month) => month.label), [
      '09',
      '10',
      '11',
      '12',
      '01',
      '02',
    ]);
    expect(months.last.count, 1);
    expect(months.first.count, 0);
  });

  test('reminder notification identifiers are stable and positive', () {
    final first = stableNotificationId('task-1@2027-04-04T20:00');
    expect(first, greaterThan(0));
    expect(stableNotificationId('task-1@2027-04-04T20:00'), first);
    expect(stableNotificationId('task-2@2027-04-04T20:00'), isNot(first));
  });
}
