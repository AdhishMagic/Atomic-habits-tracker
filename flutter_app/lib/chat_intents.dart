import 'chat_intent_weights.dart';

/// This classifier supplements, never authorizes, task or project commands.
/// Direct phrase guards keep ambiguous everyday text out of unrelated intents.
String? chatIntent(String value) {
  final s = value
      .toLowerCase()
      .trim()
      .replaceAll('’', "'")
      .replaceAll(RegExp(r'[.!?]+$'), '');
  if (s.isEmpty) return null;
  if (RegExp(
    r'^(?:(?:please|can you|could you)\s+)?(?:create|add|complete|finish|delete|remove|rename|update|list|show|search|research|look up|schedule|reschedule|start|restore|mark|set|move|remind me|call me)\b',
  ).hasMatch(s)) {
    return null;
  }
  if (RegExp(
        r'\b(?:hear|hearing|heard|listen|listening|audio|microphone|voice)\b',
      ).hasMatch(s) &&
      RegExp(r'\b(?:you|mic|microphone)\b').hasMatch(s) &&
      (RegExp(r'^(?:are|can|could|do|did|is|why|hello|hey)\b').hasMatch(s) ||
          RegExp(r'\b(?:not|cant|can.t)\b').hasMatch(s))) {
    return 'hearing';
  }
  if (RegExp(
    r"^(?:who (?:are you|is speaking to me|am i talking to)|what(?:'s| is) your name(?: again)?|what should i call you|tell me your name|introduce yourself)$",
  ).hasMatch(s)) {
    return 'identity';
  }
  if (RegExp(
    r'^(?:are you (?:still )?(?:there|here|online|available|awake|with me)|(?:hello|hey) are you there|you there(?: buddy)?|did you get my message)$',
  ).hasMatch(s)) {
    return 'presence';
  }
  if (RegExp(
    r"^how(?:'s| is| are) (?:things|everything)(?: with you| going)?$",
  ).hasMatch(s)) {
    return 'wellbeing';
  }
  if (RegExp(r'^what can i do with you$').hasMatch(s)) return 'capabilities';
  final words = RegExp(
    '[a-z]+',
  ).allMatches(s.replaceAll("'", '')).map((m) => m[0]!).toList();
  final features = <String>{
    ...words,
    for (var i = 1; i < words.length; i++) '${words[i - 1]}_${words[i]}',
  };
  for (final word in words) {
    if (word.length < 5) continue;
    for (var i = 0; i + 4 <= word.length; i++) {
      features.add('c:${word.substring(i, i + 4)}');
    }
  }
  final scores = List<int>.filled(chatIntentLabels.length, 0);
  var matched = 0;
  for (final f in features) {
    final w = chatIntentWeights[f];
    if (w == null) continue;
    matched++;
    for (var i = 0; i < scores.length; i++) {
      scores[i] += w[i];
    }
  }
  if (matched == 0) return null;
  final order = List<int>.generate(scores.length, (i) => i)
    ..sort((a, b) => scores[b].compareTo(scores[a]));
  if (scores[order[0]] - scores[order[1]] < 400) return null;
  final label = chatIntentLabels[order[0]];
  final guards = {
    'greeting':
        r'^(?:hi|hello|hey|howdy|greetings|good morning|good afternoon|good evening|morning)\b',
    'wellbeing':
        r'^(?:how (?:are|have|is|s)|what(?:.s| is| are) (?:up|you doing)|are you okay)\b',
    'thanks': r'\b(?:thank|thanks|appreciate|cheers)\b',
    'goodbye':
        r'\b(?:bye|goodbye|good night|see you|catch you|talk to you later|take care)\b',
    'capabilities':
        r'\b(?:what can you|what can i ask|how can you|capabilities|abilities|features|purpose|how do i use|what help)\b',
    'bored':
        r'\b(?:bored|nothing (?:interesting|to do)|free time|killing time|idle)\b',
    'joke': r'\b(?:joke|funny|laugh|humor)\b',
    'chat': r'\b(?:chat|conversation|talk|company)\b',
    'time': r'\b(?:time|clock)\b',
    'date': r'\b(?:date|day of the week|what day|which day|today.s day)\b',
    'identity':
        r'\b(?:your name|who are you|call you|introduce yourself|speaking to me)\b',
    'presence':
        r'\b(?:there|here|online|available|awake|with me|get my message)\b',
  };
  final pattern = guards[label];
  return pattern != null && RegExp(pattern).hasMatch(s) ? label : null;
}

/// Recognize public questions without sending any text until the existing
/// research consent prompt. Personal queries are never automatically exported.
String? publicQuestion(String input) {
  final s = input.trim();
  final match = RegExp(
    r'^(?:what (?:is|are|was|were)|who (?:is|was|are)|explain|tell me about|can you explain|describe)\s+(.+)$',
    caseSensitive: false,
  ).firstMatch(s);
  final candidate = match != null
      ? match[1]!.trim().replaceAll(RegExp(r'[?!.]+$'), '')
      : RegExp(
          r'^(?:how (?:does|do|did|is|can|to)|why (?:does|do|did|is|are)|when (?:did|was|is)|where (?:is|are|was))\s+.+',
          caseSensitive: false,
        ).hasMatch(s)
      ? s
      : null;
  if (candidate == null ||
      RegExp(
        r'\b(?:my|our|mine|me|your|you|task|tasks|project|projects|deadline|check.in)\b',
        caseSensitive: false,
      ).hasMatch(candidate)) {
    return null;
  }
  return candidate;
}

String simpleChatReply(
  String intent, {
  required String name,
  required bool fromVoice,
  required bool callMode,
  required bool micEnabled,
  required bool micListening,
  required DateTime now,
}) {
  switch (intent) {
    case 'hearing':
      if (fromVoice) {
        return 'Yes, I received your voice message. I’ll listen again after my reply.';
      }
      if (!micEnabled) {
        return 'I got your text. The microphone is muted or unavailable. Tap the microphone to speak, and I’ll show you when it’s listening.';
      }
      return micListening
          ? 'I received your text. The microphone was active, and I’ll listen again after this reply.'
          : 'I received your text. I’ll try listening again after this reply; watch for the Listening status.';
    case 'identity':
      return 'You call me $name, your personal Spidey Tracker coach. You can change my name whenever you like.';
    case 'presence':
      return 'I’m here! I received your message. What’s on your mind?';
    case 'greeting':
      return 'Hey! Good to hear from you. How’s your day going?';
    case 'wellbeing':
      return 'I’m here and ready to chat. How are things with you today?';
    case 'thanks':
      return 'Anytime. Glad I could help.';
    case 'goodbye':
      return 'Take care. We can catch up whenever you’re ready.';
    case 'capabilities':
      return 'We can talk, review your day, plan or update tasks and projects, and look up public topics. I’ll ask before changing your tracker.';
    case 'bored':
      return 'A quiet moment, huh? Want to chat about something fun, or find one small thing to enjoy?';
    case 'joke':
      return 'Why did the programmer go broke? Because they used up all their cache.';
    case 'chat':
      return 'Of course. We don’t have to talk about tasks. What’s on your mind?';
    case 'time':
      final minute = now.minute.toString().padLeft(2, '0'),
          hour = now.hour % 12 == 0 ? 12 : now.hour % 12;
      return 'It’s $hour:$minute ${now.hour >= 12 ? 'PM' : 'AM'} IST.';
    case 'date':
      const days = [
        'Monday',
        'Tuesday',
        'Wednesday',
        'Thursday',
        'Friday',
        'Saturday',
        'Sunday',
      ];
      const months = [
        'January',
        'February',
        'March',
        'April',
        'May',
        'June',
        'July',
        'August',
        'September',
        'October',
        'November',
        'December',
      ];
      return 'Today is ${days[now.weekday - 1]}, ${now.day} ${months[now.month - 1]} ${now.year}.';
    default:
      return 'I’m not sure I understood that. Could you tell me a little more?';
  }
}
