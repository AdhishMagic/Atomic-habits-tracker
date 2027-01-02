import 'dart:math' as math;

import 'emotion_weights.dart';
import 'human_emotion_weights.dart';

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

final _actionText = RegExp(
  r'^(?:(?:please|can you|could you|would you)\s+)?(?:create|add|new|schedule|reschedule|delete|remove|restore|complete|finish|start|rename|list|show|search|research|look up|explain|tell me about|what is|what are|how to|remember|set|update|mark|read|move|call me|remind me)\b',
  caseSensitive: false,
);
final _negatedEmotion = RegExp(
  r'\b(?:not|never|no longer)\s+(?:sad|happy|angry|tired|stressed|anxious|worried|frustrated|overwhelmed|excited|confused|lonely|exhausted)\b',
);
final _explicitMood = RegExp(
  r'\b(?:happy|proud|excited|joyful|thrilled|cheerful|sad|lonely|hurt|miserable|down|grieving|heartbroken|stressed|overwhelmed|anxious|nervous|worried|angry|annoyed|frustrated|irritated|fed up|tired|exhausted|drained|sleepy|worn out|burned out|burnt out|no energy|confused|unsure|uncertain|not sure|okay|alright|fine|calm|relaxed|rough day|bad day|need a rest|too much|can.t decide|cannot choose|where to begin|don.t know what to do|ready|doing fine)\b',
);
List<String> _words(String s) => RegExp('[a-z]+')
    .allMatches(s.toLowerCase().replaceAll('’', "'").replaceAll("'", ''))
    .map((m) => m[0]!)
    .toList();

/// Companion research model trained on human-labelled GoEmotions text.
/// Predictions below the calibrated abstention threshold are deliberately null.
CoachFeeling? humanFeeling(String input) {
  final words = _words(input);
  final features = <String>{
    ...words,
    for (var i = 1; i < words.length; i++) '${words[i - 1]}_${words[i]}',
  };
  for (final word in words) {
    if (word.length < 4) continue;
    final padded = '_${word}_';
    for (final n in [3, 4]) {
      for (var i = 0; i + n <= padded.length; i++) {
        features.add('c$n:${padded.substring(i, i + n)}');
      }
    }
  }
  final scores = List<int>.from(humanEmotionBias);
  var matches = 0;
  for (final feature in features) {
    final weights = humanEmotionWeights[feature];
    if (weights == null) continue;
    matches++;
    for (var i = 0; i < scores.length; i++) {
      scores[i] += weights[i];
    }
  }
  if (matches < 3) return null;
  final max = scores.reduce(math.max);
  final exps = scores
      .map((s) => math.exp((s - max) / humanEmotionScale))
      .toList();
  final total = exps.reduce((a, b) => a + b);
  final order = List<int>.generate(scores.length, (i) => i)
    ..sort((a, b) => scores[b].compareTo(scores[a]));
  final best = exps[order.first] / total, second = exps[order[1]] / total;
  if (best < humanEmotionThreshold || best - second < humanEmotionMargin) {
    return null;
  }
  return CoachFeeling.values.byName(humanEmotionLabels[order.first]);
}

CoachFeeling? classifyFeeling(String input) {
  final s = input.toLowerCase().replaceAll('’', "'").trim();
  if (_actionText.hasMatch(s) || _negatedEmotion.hasMatch(s)) return null;
  final words = _words(s);
  final personal = RegExp(
    r'\b(?:i|im|my|me|myself|feel|feeling)\b',
  ).hasMatch(s.replaceAll("'", ''));
  final shortDisclosure = words.length <= 3 && _explicitMood.hasMatch(s);
  if (!personal && !shortDisclosure) return null;

  // Explicit, familiar self-reports use the original coaching-domain model
  // (including tiredness, which is not a GoEmotions label). Use the broader
  // human-labelled model for nuanced language rather than guessing.
  if (_explicitMood.hasMatch(s)) {
    final features = <String>{
      ...words.where((w) => !emotionStop.contains(w)),
      for (var i = 1; i < words.length; i++)
        if (!emotionStop.contains(words[i - 1]) ||
            !emotionStop.contains(words[i]))
          '${words[i - 1]}_${words[i]}',
    };
    final scores = List<double>.filled(emotionLabels.length, 0);
    var matched = 0;
    for (final feature in features) {
      final weights = emotionWeights[feature];
      if (weights == null) continue;
      matched++;
      for (var i = 0; i < scores.length; i++) {
        scores[i] += weights[i];
      }
    }
    final order = List<int>.generate(scores.length, (i) => i)
      ..sort((a, b) => scores[b].compareTo(scores[a]));
    if (matched > 0 && scores[order[0]] - scores[order[1]] >= .45) {
      return CoachFeeling.values.byName(emotionLabels[order.first]);
    }
  }
  // A health statement or travel status is not a mood disclosure on its own.
  if (RegExp(
        r'\b(?:headache|fever|travel+ing|on the way|stomach ache)\b',
      ).hasMatch(s) &&
      !_explicitMood.hasMatch(s)) {
    return null;
  }
  final inferred = humanFeeling(s);
  return inferred == CoachFeeling.neutral ? null : inferred;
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
  bool _invited = false, _listenOnly = false, _askedLast = false;
  String? _topic;
  final _recentReplies = <String>[];

  String? get currentTopic => _topic;
  bool get listeningOnly => _listenOnly;
  void resumeReview() {
    _listenOnly = false;
    _invited = false;
    _askedLast = false;
  }

  // Topics come only from the current user's own words. No private profile or
  // inferred feelings are stored outside this conversation.
  String? _topicOf(String value) {
    final s = value.toLowerCase();
    if (_actionText.hasMatch(s.trim())) return null;
    const patterns = {
      'work':
          r'\b(?:work|office|manager|boss|deadline|deadlines|colleague|meeting|workload)\b',
      'study':
          r'\b(?:exam|interview|study|studies|college|assignment|test|placement)\b',
      'coding':
          r'\b(?:code|coding|bug|error|debug|programming|build failed|software|deployment)\b',
      'rest': r'\b(?:sleep|slept|rest|exhausted|tired|energy|late night)\b',
      'people':
          r'\b(?:family|friend|friends|relationship|partner|parents|mother|father|argument)\b',
      'money':
          r'\b(?:money|salary|bill|bills|financial|expenses|rent|budget)\b',
      'travel': r'\b(?:travel+ing|travel|commute|train|bus|journey)\b',
      'health': r'\b(?:headache|sick|ill|health|pain|fever)\b',
    };
    for (final e in patterns.entries) {
      if (RegExp(e.value).hasMatch(s)) return e.key;
    }
    return null;
  }

  void _openConversation() {
    _invited = true;
    if (_remaining < 6) _remaining = 6;
  }

  String _choose(List<String> choices) {
    final fresh = choices.where((s) => !_recentReplies.contains(s)).toList();
    final options = fresh.isEmpty ? choices : fresh;
    final value = options[(_turn++) % options.length];
    _recentReplies.add(value);
    if (_recentReplies.length > 8) _recentReplies.removeAt(0);
    _askedLast = value.contains('?');
    return value;
  }

  // Public for rebuilding a session from the existing in-memory chat history.
  void rememberReply(String value) {
    if (value.isEmpty) return;
    if (!_recentReplies.contains(value)) _recentReplies.add(value);
    if (_recentReplies.length > 8) _recentReplies.removeAt(0);
    _askedLast = value.contains('?');
  }

  String? _topicQuestion() => switch (_topic) {
    'work' => _choose([
      'Work sounds like part of what’s on your mind. Is it the workload, the deadline, or something else?',
      'What part of work has been getting to you?',
      'What happened at work today?',
    ]),
    'study' => _choose([
      'Which part of preparing feels hardest?',
      'Is it the preparation or the uncertainty about the result?',
      'What would make the next study session feel manageable?',
    ]),
    'coding' => _choose([
      'What’s the part of the problem you keep getting stuck on?',
      'Was there a particular error that threw you off?',
      'What’s the last thing that worked before it became difficult?',
    ]),
    'rest' => _choose([
      'Did you get a chance to rest properly?',
      'Would a little time away from everything feel helpful?',
      'What would make the rest of today easier on you?',
    ]),
    'people' => _choose([
      'What happened between you and them?',
      'Which part of that conversation has stayed with you?',
      'What would you like them to understand?',
    ]),
    'money' => _choose([
      'What part of the money situation is worrying you most?',
      'Is there a particular expense or decision on your mind?',
      'What would give you a little more breathing room?',
    ]),
    'travel' => _choose([
      'How’s the journey going?',
      'Is the travel making your day more hectic?',
      'Are you heading somewhere or on your way back?',
    ]),
    'health' => _choose([
      'Are you getting a chance to take care of yourself?',
      'What would make you more comfortable right now?',
      'Would you like to talk about how you’re doing?',
    ]),
    _ => null,
  };

  String _reflection() => switch (feeling) {
    CoachFeeling.happy => _choose([
      'I’m glad that went well.',
      'That’s a good moment to enjoy.',
      'Nice. That effort deserves some credit.',
    ]),
    CoachFeeling.sad => _choose([
      'That sounds hard.',
      'You don’t have to rush past that feeling.',
      'I’m sorry it’s been weighing on you.',
    ]),
    CoachFeeling.stressed => _choose([
      'That sounds like a lot to carry.',
      'No need to solve everything all at once.',
      'I can see why that would feel like a lot.',
    ]),
    CoachFeeling.frustrated => _choose([
      'That sounds frustrating.',
      'It’s understandable to need a moment.',
      'It can be draining when things keep going wrong.',
    ]),
    CoachFeeling.tired => _choose([
      'That sounds exhausting.',
      'Rest matters too.',
      'You don’t have to push through everything.',
    ]),
    CoachFeeling.unsure => _choose([
      'You don’t have to have it all figured out.',
      'It’s okay to take your time.',
      'Let’s not rush the decision.',
    ]),
    CoachFeeling.neutral => _choose([
      'I’m listening.',
      'Take your time.',
      'I hear what you’re saying.',
    ]),
  };

  String _situationalReflection(String input) {
    final s = input.toLowerCase();
    if (RegExp(r'\b(?:manager|boss)\b').hasMatch(s) &&
        RegExp(r'\b(?:shouted|yelled|scolded|blamed|insulted)\b').hasMatch(s)) {
      return _choose([
        'Being spoken to like that can sting.',
        'A conversation like that can stay with you for a while.',
      ]);
    }
    if (RegExp(r'\b(?:too many|piling|more|extra)\b').hasMatch(s) &&
        RegExp(r'\b(?:tasks|work|assignments|deadlines)\b').hasMatch(s)) {
      return _choose([
        'That’s a heavy workload to be handed.',
        'It’s hard to keep up when more work keeps coming in.',
      ]);
    }
    if (RegExp(r'\b(?:missed|failed|late)\b').hasMatch(s) &&
        RegExp(r'\b(?:deadline|exam|test|interview)\b').hasMatch(s)) {
      return _choose([
        'A setback like that is hard to take. It doesn’t erase your effort.',
        'One disappointing result doesn’t define all your work.',
      ]);
    }
    if (RegExp(
      r"\b(?:didn.t sleep|no sleep|barely slept|couldn.t sleep)\b",
    ).hasMatch(s)) {
      return _choose([
        'Running on little sleep makes everything feel harder.',
        'It makes sense to go easier on yourself after a night like that.',
      ]);
    }
    if (RegExp(r'\b(?:bug|error|build failed)\b').hasMatch(s) &&
        RegExp(r'\b(?:stuck|again|keeps|failed|fix)\b').hasMatch(s)) {
      return _choose([
        'Getting stuck on the same issue can be draining.',
        'Chasing an error after several tries is frustrating.',
      ]);
    }
    return _reflection();
  }

  String _advice() => switch (_topic) {
    'work' =>
      'For now, separate what is urgent from what can wait. Pick one thing you can clarify with your manager or finish in ten minutes.',
    'study' =>
      'Try one small practice session, then note what confused you. It is easier to build confidence one topic at a time.',
    'coding' =>
      'Take a short pause, then reproduce the smallest failing case. Fix one error at a time instead of chasing everything.',
    'rest' =>
      'Give yourself permission to take a proper break. Decide on one realistic thing to do when you feel ready.',
    'people' =>
      'Give yourself a moment before replying. Write down what actually happened and what you would like to say.',
    'money' =>
      'Write down the immediate concern and separate what is due soon from what can wait. Avoid rushing into a decision.',
    'travel' =>
      'Focus on getting there safely. We can plan your next step once you have a quiet moment.',
    'health' =>
      'Take care of yourself first, and seek appropriate medical help if you need it. Your tasks can wait.',
    _ =>
      'Pick one small thing you can control right now. You don’t have to solve the entire situation today.',
  };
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
    final topic = _topicOf(input);
    if (topic != null) {
      if (topic != _topic) {
        _askedLast = false;
      }
      _topic = topic;
    }
    if (state != null) {
      feeling = state;
      _remaining = state == CoachFeeling.neutral ? 0 : 6;
      if (state == CoachFeeling.neutral) {
        _invited = false;
        _listenOnly = false;
      }
    } else if (_remaining > 0) {
      if (--_remaining == 0) {
        feeling = CoachFeeling.neutral;
        _invited = false;
        _listenOnly = false;
        _topic = null;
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
      CoachFeeling.happy => (.53, 1.04, 150, 3),
      CoachFeeling.sad => (.46, .98, 230, 5),
      CoachFeeling.stressed => (.47, .99, 220, 5),
      CoachFeeling.frustrated => (.48, .99, 200, 4),
      CoachFeeling.tired => (.46, .98, 240, 5),
      CoachFeeling.unsure => (.48, 1.00, 200, 4),
      CoachFeeling.neutral => (.50, 1.00, 160, 3),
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

  /// Returns true for an explicit request to stop task talk, not a consent
  /// to modify any pending task.
  bool wantsConversation(String input) => RegExp(
    r"^(?:please\s+)?(?:just listen|let me vent|i (?:just )?want to talk|listen to me|let.s (?:just )?talk|can we (?:just )?talk|i don.t want to talk about tasks|no task talk|stop talking about tasks|don.t ask me questions|no more questions)$",
    caseSensitive: false,
  ).hasMatch(input.trim().replaceAll(RegExp(r'[.!?]+$'), ''));

  /// One meaningful response, using the disclosed topic and recent dialogue.
  /// Alternate questions with acknowledgements, avoiding an interview-like
  /// succession of generic questions. No action is executed by this policy.
  String? conversationReply(String input, CoachFeeling? stated) {
    final plain = input.toLowerCase().trim().replaceAll(RegExp(r'[.!?]+$'), '');
    if (wantsConversation(input)) {
      _listenOnly = true;
      _openConversation();
      _askedLast = false;
      return _choose([
        'Of course. I’m listening. No task talk unless you ask for it.',
        'Sure. Take your time; you don’t need to explain everything at once.',
        'Go ahead. I can just listen for a bit.',
      ]);
    }
    if (RegExp(r'^(?:thanks|thank you|thank you so much)$').hasMatch(plain)) {
      return _choose(['Anytime.', 'You’re welcome.', 'Glad I could help.']);
    }
    if (RegExp(
      r'^(?:hi|hello|hey)(?:[ ,]+(?:spidey|buddy|friend))?$|^(?:how are you|whats up|what.s up|hey buddy|hey friend)$',
    ).hasMatch(plain)) {
      _openConversation();
      return _choose([
        'Hey! How has your day been so far?',
        'Hey, good to hear from you. What’s on your mind?',
        'Hi! How are things going today?',
      ]);
    }
    if (RegExp(
      r'^(?:give me (?:some )?advice|give me (?:a )?suggestion|help me with (?:this|that|it)|what should i do about (?:this|that|it)|what do you suggest|help me figure it out)$',
    ).hasMatch(plain)) {
      _listenOnly = false;
      _openConversation();
      return _advice();
    }
    if (_invited && plain == 'no') {
      _listenOnly = true;
      return 'No problem. We can leave it there for now.';
    }
    if (_invited && RegExp(r'^(?:yes|yeah|sure|okay)$').hasMatch(plain)) {
      return _choose([
        'Go ahead, I’m listening.',
        'Take your time.',
        'Tell me a little more when you’re ready.',
      ]);
    }
    // Actual public searches, task commands and status requests belong to the
    // existing intent engine. Never interpret a task title as an emotion.
    if (_actionText.hasMatch(plain) ||
        RegExp(
          r'^(?:what (?:should i do|is next)|plan my day|status|how am i doing|show my progress|motivate me|encourage me|cancel|stop|confirm)\b',
        ).hasMatch(plain)) {
      return null;
    }

    if (stated == CoachFeeling.neutral) {
      _invited = false;
      _listenOnly = false;
      return _choose([
        'Glad you’re doing okay.',
        'Good to hear. What’s on your mind today?',
        'Nice. Is there anything you’d like to talk about?',
      ]);
    }
    if (stated != null) {
      final shouldAsk = !_listenOnly && !_askedLast;
      _openConversation();
      // Topic-specific question on a disclosure, otherwise reflect without
      // interrogating the user. Keep each spoken turn brief.
      if (shouldAsk && _topic != null) {
        final reflect = _situationalReflection(input);
        final question = _topicQuestion();
        if (question != null) return '$reflect $question';
      }
      if (!shouldAsk) return _situationalReflection(input);
      return switch (stated) {
        CoachFeeling.happy => _choose([
          'That’s worth celebrating! What went well today?',
          'I’m glad to hear that. What made today a good day?',
        ]),
        CoachFeeling.sad => _choose([
          'That sounds hard. Want to tell me what happened?',
          'I’m sorry it’s been rough. What’s been on your mind?',
        ]),
        CoachFeeling.stressed => _choose([
          'Sounds like you have a lot on your mind. What’s weighing on you most?',
          'Let’s slow down. What is making today difficult?',
        ]),
        CoachFeeling.frustrated => _choose([
          'That sounds frustrating. What part has been the hardest?',
          'I hear you. What happened?',
        ]),
        CoachFeeling.tired => _choose([
          'Sounds like you’ve had a long day. What would help you recharge?',
          'You don’t have to push through everything. Did you get a break?',
        ]),
        CoachFeeling.unsure => _choose([
          'It’s okay not to have it figured out yet. Which part feels unclear?',
          'What are you choosing between?',
        ]),
        CoachFeeling.neutral => null,
      };
    }
    final personal = RegExp(
      r'\b(?:i|im|my|me|myself|feel|feeling)\b',
    ).hasMatch(plain.replaceAll("'", ''));
    if ((_invited || (_topic != null && personal)) &&
        plain.length <= 400 &&
        !RegExp(
          r'^(?:what|how|why|when|who|which|please|create|add|new|schedule|reschedule|delete|remove|restore|complete|finish|start|rename|list|show|search|research|look up|explain|remember|set|update|mark|read|move|call|remind)\b',
        ).hasMatch(plain)) {
      final shouldAsk = !_listenOnly && !_askedLast;
      _openConversation();
      if (shouldAsk) {
        final question = _topicQuestion();
        if (question != null) return question;
        return _choose([
          'What part of that has stayed on your mind?',
          'What happened next?',
          'Would you rather talk it through or hear a suggestion?',
        ]);
      }
      return _situationalReflection(input);
    }
    return null;
  }
}

/// Break brief spoken replies at sentence boundaries so the voice can pause.
/// Long data/results are left intact (e.g. URLs, lists, and identifiers).
List<String> speechChunks(String text) {
  if (text.length <= 180 || text.length > 800 || text.contains('https://')) {
    return [text];
  }
  final sentences = text.split(RegExp(r'(?<=[.!?])\s+'));
  final chunks = <String>[];
  var current = '';
  for (final sentence in sentences) {
    if (current.isNotEmpty && current.length + sentence.length > 190) {
      chunks.add(current);
      current = '';
    }
    current = current.isEmpty ? sentence : '$current $sentence';
  }
  if (current.isNotEmpty) chunks.add(current);
  return chunks;
}

/// Prefer an installed Indian-English voice; within that locale choose the
/// highest quality offline voice instead of relying on arbitrary default.
Map<String, String>? preferLocalVoice(dynamic voices) {
  if (voices is! List) return null;
  final local = voices
      .whereType<Map>()
      .where(
        (v) =>
            v['network_required']?.toString() == '0' &&
            (v['locale']?.toString().toLowerCase().startsWith('en') ?? false) &&
            v['name'] is String,
      )
      .toList();
  if (local.isEmpty) return null;
  int score(Map v) {
    final locale = v['locale'].toString().toLowerCase().replaceAll('_', '-');
    final quality =
        ({'very high': 4, 'high': 3, 'normal': 2, 'low': 1})[v['quality']] ?? 0;
    return (locale == 'en-in' ? 100 : 0) + quality * 5;
  }

  local.sort((a, b) => score(b).compareTo(score(a)));
  return {
    'name': local.first['name'].toString(),
    'locale': local.first['locale'].toString(),
  };
}
