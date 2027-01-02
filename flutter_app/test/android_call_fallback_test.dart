import 'package:atomic_habit/call_speech.dart';
import 'package:atomic_habit/coach.dart';
import 'package:atomic_habit/models.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'persistent client errors fall back to the ordinary chat microphone',
    (tester) async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const stt = MethodChannel('plugin.csdcorp.com/speech_to_text');
      const tts = MethodChannel('flutter_tts');
      final sessions = <int>[];
      var chatListens = 0;
      messenger.setMockMethodCallHandler(CallSpeech.channel, (call) async {
        if (call.method == 'start') {
          sessions.add((call.arguments as Map)['session'] as int);
          return true;
        }
        return null;
      });
      messenger.setMockMethodCallHandler(stt, (call) async {
        if (call.method == 'listen') {
          chatListens++;
          return true;
        }
        if (call.method == 'has_permission' || call.method == 'initialize') {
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
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TypedCoach(
              data: TrackerState({}),
              busy: false,
              callMode: true,
              initialVoice: true,
              nativeCallSpeech: true,
              update: (m, p, [b]) async => true,
              confirm: (a, b) async => false,
              request: (m, p, [b]) async => {},
            ),
          ),
        ),
      );
      for (var i = 0; i < 3; i++) {
        for (var n = 0; n < 24 && sessions.length <= i; n++) {
          await tester.pump(const Duration(milliseconds: 250));
        }
        expect(sessions.length, greaterThan(i));
        await messenger.handlePlatformMessage(
          CallSpeech.channel.name,
          const StandardMethodCodec().encodeMethodCall(
            MethodCall('event', {
              'session': sessions[i],
              'kind': 'error',
              'code': 'error_client',
            }),
          ),
          (_) {},
        );
        await tester.pump();
      }
      for (var n = 0; n < 24 && chatListens == 0; n++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
      expect(sessions.toSet().length, 3);
      expect(chatListens, 1);
      await messenger.handlePlatformMessage(
        stt.name,
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('notifyStatus', 'listening'),
        ),
        (_) {},
      );
      await tester.pump();
      expect(find.textContaining('Listening… Speak now'), findsOneWidget);
      await tester.tap(find.byTooltip('Mute microphone'));
      await tester.pump();
      expect(find.byTooltip('Start microphone'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );
}
