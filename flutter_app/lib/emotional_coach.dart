import 'emotion_weights.dart';

/// These labels are tentative interpretations of words, never clinical or
/// biometric determinations. No audio, inferred mood or training data is sent.
enum CoachFeeling { happy, sad, stressed, frustrated, tired, unsure, neutral }

// A narrow explicit safety check is distinct from mood classification.
bool explicitSafetyConcern(String text) => RegExp(
  r"^\s*i\s+(?:want to|am going to|plan to|might|will)\s+(?:kill myself|end my life|hurt myself|die)\b",
  caseSensitive: false,
).hasMatch(text);

const safetyReply =
    'I’m concerned about your safety. If you might hurt yourself now, please contact local emergency services or someone nearby you trust. Are you safe right now?';

CoachFeeling? classifyFeeling(String input) {
  final s = input.toLowerCase().replaceAll('’', "'");
  // A task name, research topic, quote, or instruction is not a disclosure.
  if (RegExp(
    r'^(?:(?:please|can you|could you)\s+)?(?:create|add|new|schedule|reschedule|delete|remove|restore|complete|finish|start|rename|list|show|search|research|look up|explain|tell me about|what is|what are|how to|remember|set|update|mark|read|move|call me|remind me)\b',
  ).hasMatch(s.trim())) {
    return null;
  }
  if (RegExp(
    r'\b(?:not|never|no longer)\s+(?:sad|happy|angry|tired|stressed|anxious|worried|frustrated|overwhelmed|excited|confused|lonely|exhausted)\b',
  ).hasMatch(s)) {
    return null;
  }
  final words = RegExp(
    r'[a-z]+',
  ).allMatches(s.replaceAll("'", '')).map((m) => m[0]!).toList();
  final personal = RegExp(
    r'\b(?:i|im|my|me|myself|feel|feeling)\b',
  ).hasMatch(s.replaceAll("'", ''));
  final shortDisclosure =
      words.length <= 3 &&
      RegExp(
        r'\b(?:happy|sad|tired|stressed|overwhelmed|angry|frustrated|excited|lonely|exhausted|confused|calm|rough day|not okay|feeling down|burned out|burnt out|not sure|too much)\b',
      ).hasMatch(s);
  if (!personal && !shortDisclosure) return null;
  final features = <String>{
    ...words.where((w) => !emotionStop.contains(w)),
    for (var i = 1; i < words.length; i++)
      if (!emotionStop.contains(words[i - 1]) ||
          !emotionStop.contains(words[i]))
        '${words[i - 1]}_${words[i]}',
  };
  final scores = List<double>.filled(emotionLabels.length, 0);
  int matched = 0;
  for (final feature in features) {
    final weights = emotionWeights[feature];
    if (weights == null) continue;
    matched++;
    for (var i = 0; i < scores.length; i++) {
      scores[i] += weights[i];
    }
  }
  if (matched == 0) return null;
  final ordered = List<int>.generate(scores.length, (i) => i)
    ..sort((a, b) => scores[b].compareTo(scores[a]));
  // Abstain when several classes fit equally well rather than declaring a mood.
  if (scores[ordered[0]] - scores[ordered[1]] < .45) return null;
  return CoachFeeling.values.byName(emotionLabels[ordered[0]]);
}

class SpeechStyle {
  /// FlutterTts uses .5 for normal on Android (1.0 native), unlike Web Speech.
  final double rate, pitch;
  final Duration pause, listenPause;
  const SpeechStyle(this.rate, this.pitch, this.pause, this.listenPause);
  double get webRate => rate * 2;
}

/// A bounded, session-only context remembers the last disclosed feeling and
/// speaking preference. It cannot execute tasks or store inferred emotions.
class EmotionalCoach {
  CoachFeeling feeling = CoachFeeling.neutral;
  int _remaining = 0, _turn = 0;
  double _speed = 0;
  bool _invited = false;
  EmotionalCoach({String mood = 'okay'}) {
    if (mood == 'rough' || mood == 'hard') {
      feeling = CoachFeeling.stressed;
      _remaining = 2;
    } else if (mood == 'great') {
      feeling = CoachFeeling.happy;
      _remaining = 2;
    }
  }

  CoachFeeling? observe(String input) {
    final state = classifyFeeling(input);
    if (state != null) {
      feeling = state;
      _remaining = state == CoachFeeling.neutral ? 0 : 3;
    } else if (_remaining > 0) {
      _remaining--;
      if (_remaining == 0) {
        feeling = CoachFeeling.neutral;
        _invited = false;
      }
    }
    return state;
  }

  String? paceRequest(String phrase) {
    final s = phrase.toLowerCase().trim().replaceAll(RegExp(r'[.!?]+$'), '');
    if (RegExp(
      r'^(?:please\s+)?(?:talk|speak|say it)(?: to me)?\s+(?:more\s+)?(?:slowly|slower)$|^(?:slow down|you.re talking too fast|too fast)$',
    ).hasMatch(s)) {
      _speed = -.055;
      return 'Of course. I’ll slow down and leave a little more time between thoughts.';
    }
    if (RegExp(
      r'^(?:please\s+)?(?:talk|speak|say it)(?: to me)?\s+(?:more\s+)?(?:quickly|faster)$|^(?:speed up|too slow)$',
    ).hasMatch(s)) {
      _speed = .05;
      return 'Sure. I’ll keep it a little quicker and clear.';
    }
    if (RegExp(
      r'^(?:normal speed|speak normally|talk normally|reset speech speed)$',
    ).hasMatch(s)) {
      _speed = 0;
      return 'Back to a natural pace.';
    }
    return null;
  }

  SpeechStyle get style {
    final (rate, pitch, pause, listen) = switch (feeling) {
      CoachFeeling.happy => (.52, 1.06, 180, 4),
      CoachFeeling.sad => (.43, .96, 380, 6),
      CoachFeeling.stressed => (.44, .98, 360, 6),
      CoachFeeling.frustrated => (.45, .98, 300, 5),
      CoachFeeling.tired => (.43, .97, 400, 6),
      CoachFeeling.unsure => (.46, 1.00, 300, 5),
      CoachFeeling.neutral => (.49, 1.00, 220, 4),
    };
    return SpeechStyle(
      (rate + _speed).clamp(.36, .59),
      pitch,
      Duration(milliseconds: pause),
      Duration(seconds: listen),
    );
  }

  String checkInGreeting(String title) {
    return switch (feeling) {
      CoachFeeling.sad || CoachFeeling.stressed || CoachFeeling.tired =>
        'Hey. No rush. Did you get a chance to finish “$title”?',
      _ => 'Hey! Quick check-in. How did “$title” go? Did you finish it?',
    };
  }

  String reasonPrompt() => switch (feeling) {
    CoachFeeling.sad || CoachFeeling.stressed || CoachFeeling.tired =>
      'That’s okay. Let’s not put more pressure on you. What got in the way?',
    _ => 'No worries. What made it harder to finish this time?',
  };

  String reasonAcknowledgement() => switch (feeling) {
    CoachFeeling.sad => 'That sounds difficult. Thanks for telling me.',
    CoachFeeling.stressed =>
      'That sounds like a lot to juggle. One step at a time.',
    CoachFeeling.tired => 'That makes sense. Rest matters too.',
    CoachFeeling.frustrated =>
      'That sounds frustrating. Let’s be fair to yourself.',
    _ => 'Thanks for telling me. Let’s take one small step.',
  };

  /// Called only when no task mutation, confirmation or research is pending.
  String? conversationReply(String input, CoachFeeling? stated) {
    final plain = input.toLowerCase().trim().replaceAll(RegExp(r'[.!?]+$'), '');
    if (RegExp(r'^(?:thanks|thank you|thank you so much)$').hasMatch(plain)) {
      _invited = false;
      return 'Anytime. What would help you most right now?';
    }
    if (RegExp(
      r'^(?:how are you|whats up|what.s up|hey buddy|hey friend)$',
    ).hasMatch(plain)) {
      return 'Hey! I’m here and ready to help. How has your day been?';
    }
    if (RegExp(
      r'^(?:just listen|let me vent|i just want to talk|listen to me)$',
    ).hasMatch(plain)) {
      _invited = true;
      if (_remaining < 3) _remaining = 3;
      return 'Go ahead. Take your time. What’s on your mind?';
    }
    // Explicit emotional disclosure, not a diagnosis or a claim to know.
    if (stated != null && stated != CoachFeeling.neutral) {
      _invited = true;
      final variant = (_turn++) % 2;
      return switch (stated) {
        CoachFeeling.happy =>
          variant == 0
              ? 'That’s worth celebrating! What went well today?'
              : 'I’m glad to hear that. What helped make today a good day?',
        CoachFeeling.sad =>
          variant == 0
              ? 'That sounds hard. You don’t have to fix everything right now. Want to tell me what happened?'
              : 'Thanks for trusting me with that. Would you rather talk about it, or take a little breathing room?',
        CoachFeeling.stressed =>
          variant == 0
              ? 'Sounds like you have a lot on your mind. What’s weighing on you most right now?'
              : 'Let’s slow things down. What is the one thing making today feel difficult?',
        CoachFeeling.frustrated =>
          variant == 0
              ? 'That sounds frustrating. What part has been the hardest?'
              : 'I hear you. Would it help to talk through what happened or work out a different approach?',
        CoachFeeling.tired =>
          variant == 0
              ? 'Sounds like you’ve had a long day. Would a short break help, or do you want to make the next task smaller?'
              : 'Let’s go easy for a moment. What would help you recharge?',
        CoachFeeling.unsure =>
          variant == 0
              ? 'It’s okay not to have it figured out yet. Which part feels unclear?'
              : 'Let’s take it one decision at a time. What are you choosing between?',
        CoachFeeling.neutral => null,
      };
    }
    if (stated == CoachFeeling.neutral) {
      _invited = false;
      return 'Glad to hear you’re doing okay. What would you like to focus on next?';
    }
    // A short follow-up only after an emotional invitation. Never override an
    // explicit action or query, even if it contains an emotional word.
    if (_invited &&
        _remaining > 0 &&
        plain.length <= 180 &&
        !RegExp(
          r'^(?:yes|no|cancel|confirm|stop|what|how|why|when|who|which|please|create|add|new|schedule|reschedule|delete|remove|restore|complete|finish|start|rename|list|show|search|research|look up|explain|remember|set|update|mark|read|move|call|remind|motivate|encourage)\b',
        ).hasMatch(plain)) {
      _invited = false;
      if (feeling != CoachFeeling.happy &&
          RegExp(
            r'\b(?:work|office|manager|deadline|deadlines|project)\b',
          ).hasMatch(plain)) {
        return 'Work sounds like part of what’s on your mind. Is it the workload, the deadline, or something else?';
      }
      if (feeling != CoachFeeling.happy &&
          RegExp(r'\b(?:exam|interview|study|studies)\b').hasMatch(plain)) {
        return 'That can be a lot to carry. Which part of preparing feels hardest?';
      }
      return feeling == CoachFeeling.happy
          ? 'Nice! What helped you make that happen?'
          : 'Thanks for telling me. Would you like me to simply listen, or help you pick one practical next step?';
    }
    return null;
  }
}

/// Break brief spoken replies at sentence boundaries so the voice can pause.
/// Long data/results are left intact (e.g. URLs, lists, and identifiers).
List<String> speechChunks(String text) {
  if (text.length > 420 || text.contains('https://')) return [text];
  return text
      .split(RegExp(r'(?<=[.!?])\s+'))
      .where((s) => s.trim().isNotEmpty)
      .toList();
}
