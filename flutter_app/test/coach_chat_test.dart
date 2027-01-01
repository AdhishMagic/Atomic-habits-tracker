import 'package:atomic_habit/api.dart';
import 'package:atomic_habit/coach.dart';
import 'package:atomic_habit/device_services.dart';
import 'package:atomic_habit/models.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'foreground calls exclude completed, removed, stale, and seen tasks',
    () {
      final now = DateTime.parse('2027-01-02T10:05:00+05:30');
      Json task(String id, String due, {String status = 'pending'}) => {
        'id': id,
        'status': status,
        'due_at': due,
      };
      expect(
        dueCallKeys(
          [
            task('open', '2027-01-02T09:55'),
            task('future', '2027-01-02T10:01'),
            task('done', '2027-01-02T09:50', status: 'done'),
            task('old', '2026-12-30T08:00'),
            task('seen', '2027-01-02T09:50'),
            {...task('deleted', '2027-01-02T09:50'), 'deleted_at': 'yesterday'},
          ],
          {'seen@2027-01-02T09:50'},
          now,
        ),
        ['open@2027-01-02T09:55'],
      );
    },
  );

  test('natural language snooze requires one clear callback duration', () {
    expect(
      parseCallbackDelay("I'm travelling now update me after 1hr"),
      const Duration(hours: 1),
    );
    expect(
      parseCallbackDelay('Call me in two hours'),
      const Duration(hours: 2),
    );
    expect(
      parseCallbackDelay('remind me after 30 min'),
      const Duration(minutes: 30),
    );
    expect(parseCallbackDelay('after 1 hour'), const Duration(hours: 1));
    expect(parseCallbackDelay('update me after 1hr or 2hr'), isNull);
    expect(parseCallbackDelay('reschedule task Read for tomorrow'), isNull);
    expect(parseCallbackDelay('do not call me after 1 hour'), isNull);
    expect(parseCallbackDelay('call me in 25 hours'), isNull);
  });

  test(
    'snooze overrides original due time and is removed for changed tasks',
    () {
      final now = DateTime.parse('2027-01-02T10:05:00+05:30');
      final task = <String, dynamic>{
        'id': 'one',
        'status': 'pending',
        'due_at': '2027-01-02T09:50',
      };
      final until = now.add(const Duration(hours: 2));
      final snoozes = {'one@2027-01-02T09:50': until.millisecondsSinceEpoch};
      expect(dueCallKeys([task], {}, now, snoozes: snoozes), isEmpty);
      expect(dueCallKeys([task], {}, until, snoozes: snoozes), [
        'one@2027-01-02T09:50',
      ]);
      expect(task['due_at'], '2027-01-02T09:50');
      expect(
        callReminderPlan(
          [
            {...task, 'status': 'done'},
          ],
          {},
          snoozes,
          now,
        ),
        isEmpty,
      );
      expect(
        callReminderPlan(
          [
            {...task, 'due_at': '2027-01-02T13:00'},
          ],
          {},
          snoozes,
          now,
        ).single.key,
        'one@2027-01-02T13:00',
      );
    },
  );

  testWidgets(
    'travel callback bypasses pending task writes and schedules only reminder',
    (tester) async {
      tester.view.physicalSize = const Size(393, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final callbacks = <Duration>[];
      final changes = <String>[];
      var closed = false;
      const dueAt = '2027-01-02T09:00';
      final data = TrackerState({
        'tasks': [
          {
            'id': 'one',
            'title': 'Read',
            'status': 'pending',
            'due_at': dueAt,
            'updated_at': 'rev1',
          },
        ],
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TypedCoach(
              data: data,
              busy: false,
              callMode: true,
              taskId: 'one',
              update: (method, path, [body]) async {
                changes.add(path);
                return true;
              },
              confirm: (title, body) async => false,
              request: (method, path, [body]) async => {},
              onSnooze: (duration) async {
                callbacks.add(duration);
                return DateTime(2027, 1, 2, 12);
              },
              onCallbackScheduled: () async {
                closed = true;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'yes');
      await tester.tap(find.byTooltip('Send message'));
      await tester.pumpAndSettle();
      expect(changes, isEmpty);
      await tester.enterText(
        find.byType(TextField),
        "I'm travelling now update me after 2 hr",
      );
      await tester.tap(find.byTooltip('Send message'));
      await tester.pumpAndSettle();
      expect(changes, isEmpty);
      expect(callbacks, [const Duration(hours: 2)]);
      expect(closed, true);
      expect(
        find.textContaining('Your task deadline stays the same'),
        findsOneWidget,
      );
      expect(data.tasks.single['due_at'], dueAt);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('chat on mobile confirms or cancels a task before writing', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final calls = <Json>[];
    final messages = <CoachMessage>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TypedCoach(
            data: TrackerState({}),
            busy: false,
            history: messages,
            update: (method, path, [body]) async {
              calls.add({'method': method, 'path': path, 'body': body});
              return true;
            },
            request: (method, path, [body]) async => {},
            confirm: (title, body) async => false,
            onCall: () async {},
            onSettings: () async {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('Call coach'), findsOneWidget);
    expect(find.byTooltip('Coach settings'), findsOneWidget);
    expect(find.text('Reflection'), findsNothing);
    await tester.enterText(find.byType(TextField), 'create task Read');
    await tester.tap(find.byTooltip('Send message'));
    await tester.pumpAndSettle();
    expect(calls, isEmpty);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(calls, isEmpty);
    await tester.enterText(find.byType(TextField), 'create task Read');
    await tester.tap(find.byTooltip('Send message'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(calls.single['path'], '/tasks');
    expect((calls.single['body'] as Json)['title'], 'Read');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'project create, rename, and delete wait for explicit confirmation',
    (tester) async {
      tester.view.physicalSize = const Size(393, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final project = {
        'id': 'project-1',
        'name': 'Home',
        'description': 'House projects',
        'color': 'mint',
        'updated_at': 'rev1',
      };
      final linkedTask = {
        'id': 'task-1',
        'title': 'Repair shelf',
        'status': 'pending',
        'project_id': 'project-1',
      };
      final data = TrackerState({
        'projects': [project],
        'tasks': [linkedTask],
      });
      final writes = <Json>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TypedCoach(
              data: data,
              busy: false,
              update: (method, path, [body]) async {
                writes.add({'method': method, 'path': path, 'body': body});
                return true;
              },
              request: (method, path, [body]) async => {
                'projects': [project],
                'tasks': [linkedTask],
              },
              confirm: (title, body) async => false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(CircleAvatar), findsWidgets);

      await tester.enterText(find.byType(TextField), 'create project Garden');
      await tester.tap(find.byTooltip('Send message'));
      await tester.pumpAndSettle();
      expect(writes, isEmpty);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(writes, isEmpty);

      await tester.enterText(find.byType(TextField), 'create project Garden');
      await tester.tap(find.byTooltip('Send message'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(writes.single['method'], 'POST');
      expect(writes.single['path'], '/projects');
      expect((writes.single['body'] as Json)['name'], 'Garden');

      await tester.enterText(
        find.byType(TextField),
        'rename project Home to Studio',
      );
      await tester.tap(find.byTooltip('Send message'));
      await tester.pumpAndSettle();
      expect(writes, hasLength(1));
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(writes[1]['method'], 'PATCH');
      expect(writes[1]['path'], '/projects/project-1');
      expect((writes[1]['body'] as Json)['name'], 'Studio');

      await tester.enterText(find.byType(TextField), 'delete project Home');
      await tester.tap(find.byTooltip('Send message'));
      await tester.pumpAndSettle();
      expect(writes, hasLength(2));
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(writes[2]['method'], 'DELETE');
      expect(writes[2]['path'], '/projects/project-1');
      expect((writes[2]['body'] as Json)['confirmed'], isTrue);
      expect((writes[2]['body'] as Json)['expected_task_count'], 1);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('call completion requires explicit second confirmation', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final calls = <Json>[];
    final data = TrackerState({
      'tasks': [
        {
          'id': 'one',
          'title': 'Read',
          'status': 'pending',
          'updated_at': 'rev1',
        },
      ],
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TypedCoach(
            data: data,
            busy: false,
            callMode: true,
            taskId: 'one',
            update: (method, path, [body]) async {
              calls.add({'method': method, 'path': path, 'body': body});
              return true;
            },
            request: (method, path, [body]) async => {},
            confirm: (title, body) async => false,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'yes');
    await tester.tap(find.byTooltip('Send message'));
    await tester.pumpAndSettle();
    expect(calls, isEmpty);
    await tester.enterText(find.byType(TextField), 'yes');
    await tester.tap(find.byTooltip('Send message'));
    await tester.pumpAndSettle();
    expect(calls.single['path'], '/tasks/one/checkin');
    expect(calls.single['body'], {
      'outcome': 'done',
      'expected_updated_at': 'rev1',
      'confirmed': true,
    });
    await tester.pumpWidget(const SizedBox());
  });
}
