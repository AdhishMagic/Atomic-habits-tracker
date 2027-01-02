import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:atomic_habit/coach.dart';
import 'package:atomic_habit/models.dart';
import 'package:atomic_habit/chat_intents.dart';
import 'package:atomic_habit/expanded_intents.dart';
import 'package:atomic_habit/call_speech.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'hearing question is meaningful without pretending typed text is voice',
    () {
      expect(chatIntent('are you hearing?'), 'hearing');
      expect(chatIntent('can you hear my voice right now'), 'hearing');
      final typed = simpleChatReply(
        'hearing',
        name: 'EDITH',
        fromVoice: false,
        callMode: true,
        micEnabled: false,
        micListening: false,
        now: DateTime(2027),
      );
      expect(typed, anyOf(contains('received'), contains('got your text')));
      expect(typed, contains('microphone'));
      expect(typed, isNot(contains('received your voice')));
      final spoken = simpleChatReply(
        'hearing',
        name: 'EDITH',
        fromVoice: true,
        callMode: true,
        micEnabled: true,
        micListening: true,
        now: DateTime(2027),
      );
      expect(spoken, contains('received your voice message'));
      expect(chatIntent('what is your name'), 'identity');
      expect(chatIntent('create task Call me'), isNull);
      expect(publicQuestion('what is quantum physics?'), 'quantum physics');
      expect(publicQuestion('what is my password?'), isNull);
    },
  );

  test('shared chat intent regression phrases and separate fact queries', () {
    final d =
        jsonDecode(
              File('../coach-training/chat_intents.json').readAsStringSync(),
            )
            as Map<String, dynamic>;
    final rows = d['testing'] as Map<String, dynamic>;
    for (final entry in rows.entries) {
      for (final v in (entry.value as List).cast<String>()) {
        expect(chatIntent(v) ?? 'neutral', entry.key, reason: v);
      }
    }
    expect(publicQuestion('tell me about cricket'), 'cricket');
    expect(publicQuestion('can you explain my work report'), isNull);
  });
  test('human-labelled intent paraphrases and safe rejection', () {
    expect(expandedIntent('plan for the day'), 'plan_day');
    expect(humanChatIntent('what does my schedule look like'), 'plan_day');
    expect(
      expandedIntent('can you tell me what is currently on my to do list'),
      'list_tasks',
    );
    expect(expandedIntent('I feel lonely today'), isNull);
    expect(expandedIntent('please create task Write report'), isNull);
    expect(expandedIntent('what is quantum physics'), isNull);
    expect(expandedIntent('yes'), 'ack');
  });

  testWidgets('screenshot dialogue plans real tasks without a write', (
    tester,
  ) async {
    final writes = <String>[];
    final history = <CoachMessage>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TypedCoach(
            data: TrackerState({
              'tasks': [
                {
                  'id': 'a',
                  'title': 'Study Dart',
                  'status': 'pending',
                  'priority': 'high',
                },
                {'id': 'b', 'title': 'Read a book', 'status': 'pending'},
              ],
            }),
            busy: false,
            history: history,
            update: (m, p, [b]) async {
              writes.add(p);
              return true;
            },
            confirm: (a, b) async => false,
            request: (m, p, [b]) async => {},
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

    await say('hey buddy');
    await say('fine');
    expect(history.last.text, contains('Shall we plan'));
    await say('yes');
    expect(history.last.text, contains('Study Dart'));
    await say('plan for the day');
    expect(history.last.text, contains('Study Dart'));
    expect(history.last.text, contains('Read a book'));
    expect(writes, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Android call recognizer recreates after error_client and ignores stale events',
    (tester) async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const tts = MethodChannel('flutter_tts');
      const stt = MethodChannel('plugin.csdcorp.com/speech_to_text');
      final starts = <int>[], stops = <int>[];
      messenger.setMockMethodCallHandler(CallSpeech.channel, (call) async {
        if (call.method == 'start') {
          starts.add((call.arguments as Map)['session'] as int);
          return true;
        }
        if (call.method == 'stop') {
          stops.add((call.arguments as Map)['session'] as int);
          return null;
        }
        return null;
      });
      messenger.setMockMethodCallHandler(stt, (call) async {
        if (call.method == 'has_permission' ||
            call.method == 'initialize' ||
            call.method == 'listen') {
          return true;
        }
        return null;
      });
      messenger.setMockMethodCallHandler(
        tts,
        (call) async => call.method == 'getVoices' ? <Object>[] : 1,
      );
      addTearDown(() {
        messenger.setMockMethodCallHandler(CallSpeech.channel, null);
        messenger.setMockMethodCallHandler(stt, null);
        messenger.setMockMethodCallHandler(tts, null);
      });
      final history = <CoachMessage>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TypedCoach(
              data: TrackerState({}),
              busy: false,
              callMode: true,
              initialVoice: true,
              nativeCallSpeech: true,
              history: history,
              update: (m, p, [b]) async => true,
              confirm: (x, y) async => false,
              request: (m, p, [b]) async => {},
            ),
          ),
        ),
      );
      Future<void> waitFor(int n) async {
        for (var i = 0; i < 20 && starts.length < n; i++) {
          await tester.pump(const Duration(milliseconds: 250));
        }
        expect(starts.length, greaterThanOrEqualTo(n));
      }

      Future<void> event(
        int id,
        String kind, {
        String? text,
        String? code,
      }) async {
        await messenger.handlePlatformMessage(
          CallSpeech.channel.name,
          const StandardMethodCodec().encodeMethodCall(
            MethodCall('event', {
              'session': id,
              'kind': kind,
              'text': text,
              'code': code,
            }),
          ),
          (_) {},
        );
        await tester.pump();
      }

      await waitFor(1);
      final first = starts.first;
      await event(first, 'error', code: 'error_client');
      await waitFor(2);
      expect(starts[1], isNot(first));
      await event(first, 'error', code: 'error_client');
      await event(starts[1], 'listening');
      expect(find.textContaining('Listening… Speak now'), findsOneWidget);
      await event(starts[1], 'partial', text: 'are you');
      expect(find.textContaining('are you'), findsWidgets);
      await event(starts[1], 'final', text: 'are you hearing?');
      await waitFor(3);
      expect(
        history.any((m) => m.text.contains('received your voice message')),
        isTrue,
      );
      await event(starts[2], 'listening');
      await tester.tap(find.byTooltip('Mute microphone'));
      await tester.pump();
      expect(stops, contains(starts[2]));
      expect(find.byTooltip('Start microphone'), findsOneWidget);
      await event(starts[2], 'final', text: 'stale speech');
      expect(history.any((m) => m.text == 'stale speech'), isFalse);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );
  testWidgets(
    'ordinary factual question offers approved public lookup and readable result',
    (tester) async {
      final calls = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TypedCoach(
              data: TrackerState({}),
              busy: false,
              update: (m, p, [b]) async {
                calls.add('WRITE');
                return true;
              },
              confirm: (t, b) async {
                calls.add('CONFIRM');
                return true;
              },
              request: (m, p, [b]) async {
                calls.add(p);
                return {
                  'sources': [
                    {
                      'title': 'Quantum physics',
                      'snippet': 'Test public explanation.',
                      'source': 'Test reference',
                      'url': 'https://example.test',
                    },
                  ],
                };
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextField),
        'what is quantum physics?',
      );
      await tester.tap(find.byTooltip('Send message'));
      await tester.pumpAndSettle();
      expect(calls, ['CONFIRM', '/research']);
      expect(find.textContaining('Test public explanation'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'permission transition retains chat, receives speech, and resumes listening',
    (tester) async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const stt = MethodChannel('plugin.csdcorp.com/speech_to_text');
      const tts = MethodChannel('flutter_tts');
      final grant = Completer<bool>();
      var initCalls = 0, listenCalls = 0;
      messenger.setMockMethodCallHandler(stt, (call) async {
        if (call.method == 'initialize') {
          initCalls++;
          return grant.future;
        }
        if (call.method == 'listen') {
          listenCalls++;
          return true;
        }
        if (call.method == 'has_permission') return true;
        return null;
      });
      messenger.setMockMethodCallHandler(tts, (call) async {
        if (call.method == 'getVoices') return <Object>[];
        return 1;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(stt, null);
        messenger.setMockMethodCallHandler(tts, null);
      });
      final history = <CoachMessage>[];
      late StateSetter change;
      var active = true;
      final writes = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, set) {
                change = set;
                return Visibility(
                  visible: active,
                  maintainState: true,
                  child: TypedCoach(
                    data: TrackerState({
                      'coachProfile': {'coach_name': 'EDITH'},
                    }),
                    busy: false,
                    callMode: true,
                    initialVoice: true,
                    active: active,
                    history: history,
                    update: (m, p, [b]) async {
                      writes.add(p);
                      return true;
                    },
                    confirm: (a, b) async => false,
                    request: (m, p, [b]) async => {},
                  ),
                );
              },
            ),
          ),
        ),
      );
      // Wait for greeting TTS and then permission initialization.
      for (var i = 0; i < 10 && initCalls == 0; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
      expect(initCalls, 1);
      final initialGreetings = history.length;
      expect(initialGreetings, 1);
      // Android permission screen makes the app temporarily inactive/covered.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      change(() => active = false);
      await tester.pump();
      expect(listenCalls, 0);
      grant.complete(true);
      await tester.pump();
      expect(listenCalls, 0);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      change(() => active = true);
      for (var i = 0; i < 10 && listenCalls == 0; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
      expect(listenCalls, 1);
      expect(history.length, initialGreetings);
      Future<void> event(String method, String payload) async {
        await messenger.handlePlatformMessage(
          stt.name,
          const StandardMethodCodec().encodeMethodCall(
            MethodCall(method, payload),
          ),
          (_) {},
        );
        await tester.pump();
      }

      await event('notifyStatus', 'listening');
      expect(find.textContaining('Listening… Speak now.'), findsOneWidget);
      await event(
        'textRecognition',
        jsonEncode({
          'alternates': [
            {'recognizedWords': 'are you hearing?', 'confidence': 1.0},
          ],
          'resultType': 2,
        }),
      );
      for (var i = 0; i < 10 && listenCalls < 2; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
      expect(
        history.any((m) => m.text.contains('received your voice message')),
        isTrue,
      );
      expect(listenCalls, greaterThanOrEqualTo(2));
      expect(writes, isEmpty);
      await event('notifyStatus', 'listening');
      await tester.tap(find.byTooltip('Mute microphone'));
      await tester.pump();
      final before = listenCalls;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      change(() => active = false);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      change(() => active = true);
      await tester.pump(const Duration(seconds: 2));
      expect(listenCalls, before);
      expect(find.byTooltip('Start microphone'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'are you hearing?');
      await tester.tap(find.byTooltip('Send message'));
      await tester.pumpAndSettle();
      expect(history.last.text, contains('got your text'));
      expect(history.last.text, isNot(contains('list tasks')));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );
}
