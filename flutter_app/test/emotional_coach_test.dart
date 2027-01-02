import 'dart:convert';
import 'dart:io';
import 'package:atomic_habit/emotional_coach.dart';
import 'package:atomic_habit/coach.dart';
import 'package:atomic_habit/models.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'trained model recognizes common self-reported feelings and abstains',
    () {
      const examples = {
        "I'm sad": CoachFeeling.sad,
        "I'm really thrilled today": CoachFeeling.happy,
        "I am annoyed with myself": CoachFeeling.frustrated,
        "I feel anxious and under pressure": CoachFeeling.stressed,
        "I feel completely exhausted": CoachFeeling.tired,
        "I feel uncertain about my choice": CoachFeeling.unsure,
        "I am doing fine today": CoachFeeling.neutral,
      };
      examples.forEach(
        (phrase, expected) =>
            expect(classifyFeeling(phrase), expected, reason: phrase),
      );
      for (final v in [
        "create task Sad songs",
        "I am not sad",
        "search web for stress",
        "What is anxiety?",
        "I'm travelling now",
        "yes",
        "I have a headache",
      ]) {
        expect(classifyFeeling(v), isNull, reason: v);
      }
    },
  );
  test('shared held-out synthetic examples pass Dart inference', () {
    final dataset =
        jsonDecode(File('../coach-training/emotions.json').readAsStringSync())
            as Map<String, dynamic>;
    final eval = dataset['evaluation'] as Map<String, dynamic>;
    for (final entry in eval.entries) {
      for (final phrase in (entry.value as List).cast<String>()) {
        expect(
          classifyFeeling(phrase),
          CoachFeeling.values.byName(entry.key),
          reason: phrase,
        );
      }
    }
  });
  test(
    'voice rate uses natural Android range, remembers context, and obeys preference',
    () {
      final mood = EmotionalCoach();
      final neutral = mood.style;
      mood.observe("I'm tired");
      expect(mood.style.rate, lessThan(neutral.rate));
      expect(mood.style.listenPause, greaterThan(neutral.listenPause));
      expect(mood.style.pause, greaterThan(neutral.pause));
      mood.observe('yes');
      expect(mood.feeling, CoachFeeling.tired);
      final slow = mood.style.rate;
      expect(mood.paceRequest('talk faster'), isNotNull);
      expect(mood.style.rate, greaterThan(slow));
      expect(mood.paceRequest('speak slower'), isNotNull);
      expect(mood.style.rate, lessThan(slow));
      mood.observe("I'm okay");
      expect(mood.feeling, CoachFeeling.neutral);
      expect(mood.style.rate, inInclusiveRange(.36, .59));
      expect(speechChunks('No rush. What happened?'), [
        'No rush. What happened?',
      ]);
      expect(explicitSafetyConcern('I want to hurt myself'), isTrue);
      expect(explicitSafetyConcern('create task safety plan'), isFalse);
    },
  );
  test('varied, tentative, gentle replies avoid shaming', () {
    final c = EmotionalCoach();
    final a = c.conversationReply("I'm stressed", c.observe("I'm stressed"));
    final b = c.conversationReply("I'm stressed", c.observe("I'm stressed"));
    expect(a, isNot(b));
    expect(a, contains('?'));
    expect(
      c.conversationReply('work deadlines', c.observe('work deadlines')),
      contains('work'),
    );
    expect(c.reasonAcknowledgement(), contains('juggle'));
  });
  test('human-trained layer handles less literal emotional wording', () {
    final scenarios =
        jsonDecode(
              File(
                '../coach-training/conversation_v2_scenarios.json',
              ).readAsStringSync(),
            )
            as Map<String, dynamic>;
    for (final row in (scenarios['human_layer'] as List).cast<Map>()) {
      final phrase = row['input'] as String;
      final expected = CoachFeeling.values.byName(row['expected'] as String);
      expect(humanFeeling(phrase), expected, reason: phrase);
      expect(classifyFeeling(phrase), expected, reason: phrase);
    }
    expect(classifyFeeling('I am not sad'), isNull);
    expect(classifyFeeling('create task I hate this'), isNull);
  });
  test('multi-turn topic, grounded reflection, listen mode, then advice', () {
    final c = EmotionalCoach();
    String? say(String v) => c.conversationReply(v, c.observe(v));
    final first = say("I'm stressed about work")!;
    expect(first, contains('?'));
    final second = say('My boss gave me too many assignments')!;
    expect(second, contains('work'));
    expect(second, isNot(contains('?')));
    expect(c.currentTopic, 'work');
    expect(say("I haven't managed to finish them"), contains('?'));
    expect(say('just listen'), isNot(contains('?')));
    expect(say('I feel overwhelmed'), isNot(contains('?')));
    expect(say('He keeps adding more work'), isNot(contains('?')));
    expect(say('give me advice'), contains('manager'));
    expect(say('create task Submit report'), isNull);
  });
  test(
    'prefers high-quality installed Indian-English voice, never network voice',
    () {
      final chosen = preferLocalVoice([
        {
          'locale': 'en-IN',
          'name': 'remote',
          'network_required': '1',
          'quality': 'very high',
        },
        {
          'locale': 'en-IN',
          'name': 'local-low',
          'network_required': '0',
          'quality': 'low',
        },
        {
          'locale': 'en-IN',
          'name': 'local-high',
          'network_required': '0',
          'quality': 'high',
        },
        {
          'locale': 'en-US',
          'name': 'local-us',
          'network_required': '0',
          'quality': 'very high',
        },
      ]);
      expect(chosen?['name'], 'local-high');
      expect(
        preferLocalVoice([
          {'locale': 'en-IN', 'name': 'remote', 'network_required': '1'},
        ]),
        isNull,
      );
    },
  );
  testWidgets(
    'emotional disclosure pauses missed-task check-in without writes; explicit confirmation still works',
    (tester) async {
      tester.view.physicalSize = const Size(393, 852);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final writes = <String>[];
      final data = TrackerState({
        'tasks': [
          {
            'id': 'one',
            'title': 'Read',
            'status': 'pending',
            'updated_at': 'r1',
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
                writes.add(path);
                return true;
              },
              confirm: (title, message) async => true,
              request: (method, path, [body]) async => {'tasks': data.tasks},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> say(String text) async {
        await tester.enterText(find.byType(TextField), text);
        await tester.tap(find.byTooltip('Send message'));
        await tester.pumpAndSettle();
      }

      await say("I'm stressed");
      expect(find.textContaining('pause the task check-in'), findsOneWidget);
      expect(writes, isEmpty);
      await say('yes');
      expect(writes, isEmpty);
      await say('resume check-in');
      await say('done');
      expect(writes, isEmpty);
      await say('just listen');
      expect(find.textContaining('No task changes were made'), findsOneWidget);
      await say('yes');
      expect(writes, isEmpty);
      await say('resume check-in');
      await say('done');
      expect(writes, isEmpty);
      await say('yes');
      expect(writes, ['/tasks/one/checkin']);
      await say('speak slower');
      expect(find.textContaining('slow down'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
