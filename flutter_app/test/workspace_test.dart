import 'package:atomic_habit/api.dart';
import 'package:atomic_habit/coach.dart';
import 'package:atomic_habit/main.dart';
import 'package:atomic_habit/models.dart';
// Compatibility with the pinned Flutter SDK and existing Material widget library.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeApi implements TrackerApi {
  @override
  final bool isStaging;
  FakeApi({this.isStaging = false});

  bool loggedIn = false;
  final tasks = <Json>[];
  @override
  Future<bool> restoreSession() async => loggedIn;
  @override
  Future<void> login(String email, String password) async {
    loggedIn = true;
  }

  @override
  Future<void> logout() async {
    loggedIn = false;
  }

  @override
  Future<Json> request(String method, String path, [Json? body]) async {
    if (path == '/state') {
      return {'tasks': tasks, 'projects': [], 'subtasks': [], 'checkins': []};
    }
    if (method == 'POST' && path == '/tasks') {
      tasks.add({
        ...body!,
        'id': 'test-task',
        'status': 'pending',
        'updated_at': '2027-01-01T00:00:00Z',
        'deleted_at': null,
      });
      return {'id': 'test-task'};
    }
    throw UnimplementedError('$method $path');
  }

  @override
  Future<BinaryResponse> download(
    String method,
    String path, [
    Json? body,
  ]) async => throw UnimplementedError('$method $path');
}

void main() {
  test(
    'India time day and schedule formatting are independent of device zone',
    () {
      expect(istDay(DateTime.utc(2026, 12, 31, 20)), '2027-01-01');
      expect(localSchedule(DateTime(2027, 1, 1), 9, 5), '2027-01-01T09:05');
    },
  );
  test(
    'coach rejects ambiguous and negative commands; proposes exact tasks',
    () {
      final data = TrackerState({
        'tasks': [
          {'id': 'one', 'title': 'Read', 'updated_at': 'rev1'},
          {'id': 'two', 'title': 'Exercise', 'updated_at': 'rev2'},
        ],
      });
      expect(proposeCoach('do not complete task Read', data), isNull);
      expect(proposeCoach('complete task Re', data), isNull);
      final p = proposeCoach('complete task Read', data)!;
      expect(p.path, '/tasks/one');
      expect(p.body['expected_updated_at'], 'rev1');
      expect(p.body['confirmed'], isTrue);
    },
  );
  test('native model retains task history and archive eligibility', () {
    final data = TrackerState({
      'reportHistory': [
        {'task_id': 'one', 'event': 'completed', 'created_at': '2027-01-01'},
      ],
      'expiredRecovery': 3,
      'archiveEligible': 3,
    });
    expect(data.reportHistory.single['event'], 'completed');
    expect(data.expiredRecovery, 3);
    expect(data.archiveEligible, 3);
  });
  testWidgets('native login and task creation on a mobile-sized screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = FakeApi(isStaging: true);
    await tester.pumpWidget(AtomicHabit(api: api));
    await tester.pumpAndSettle();
    expect(find.text('Spidey Tracker Preview'), findsOneWidget);
    expect(find.text('Staging test account'), findsOneWidget);
    expect(
      find.textContaining('does not use your production login or data'),
      findsOneWidget,
    );
    await tester.enterText(find.byType(TextField).at(0), 'owner@example.test');
    await tester.enterText(find.byType(TextField).at(1), 'test password');
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Make today count.'), findsOneWidget);
    await tester.tap(find.text('Add task'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Task'),
      'Native UI test',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(api.tasks.single['title'], 'Native UI test');
    await tester.tap(find.byIcon(Icons.checklist));
    await tester.pumpAndSettle();
    expect(find.text('Native UI test'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('desktop uses native navigation rail', controllerDesktop);
}

Future<void> controllerDesktop(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1440, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(AtomicHabit(api: FakeApi()..loggedIn = true));
  await tester.pumpAndSettle();
  expect(find.byType(NavigationRail), findsOneWidget);
  expect(find.byType(NavigationBar), findsNothing);
  await tester.pumpWidget(const SizedBox());
}
