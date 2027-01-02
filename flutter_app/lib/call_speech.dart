import 'package:flutter/services.dart';

/// Separate native recognition channel for connected Android calls.
/// Session IDs ensure old cancelled recognizers cannot interrupt a later turn.
class CallSpeech {
  static const channel = MethodChannel('atomic_habit/call_speech');
  static int _sequence = 0;
  int? _session;

  Future<bool> start({
    String? locale,
    required void Function(String, String?) onEvent,
  }) async {
    final session = ++_sequence;
    _session = session;
    channel.setMethodCallHandler((call) async {
      if (call.method != 'event' || call.arguments is! Map) return;
      final args = call.arguments as Map;
      if (_session != session || args['session'] != session) return;
      final kind = args['kind']?.toString() ?? '';
      final value = (kind == 'error' ? args['code'] : args['text'])?.toString();
      if (kind == 'final' || kind == 'error') _session = null;
      onEvent(kind, value);
    });
    try {
      return await channel.invokeMethod<bool>('start', {
            'session': session,
            'locale': locale,
          }) ==
          true;
    } catch (_) {
      if (_session == session) _session = null;
      rethrow;
    }
  }

  Future<void> stop() async {
    final id = _session;
    _session = null;
    if (id != null) {
      try {
        await channel.invokeMethod<void>('stop', {'session': id});
      } catch (_) {}
    }
  }
}
