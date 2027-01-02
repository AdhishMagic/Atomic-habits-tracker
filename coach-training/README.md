# Spidey emotional conversation model (v1)
This is a small local, supervised multinomial Naive Bayes **text** classifier,
not a generative AI language model or a clinical mood detector. It uses 154
original synthetic labelled utterances (22 for each of seven classes:
happy, sad, stressed, frustrated, tired, unsure and neutral) and one separate
21-utterance synthetic test set. A small held-out set is a regression check,
not evidence of general real-world accuracy. No user logs or external AI keys
are used. Inference accepts typed text or the transcript produced by the
device speech recognition service, and abstains on ambiguous or insufficient
evidence. It does not analyze microphone acoustics, identity, or health.

## Reproduce training
From repository root:
```
node coach-training/train.mjs
cd flutter_app
dart format lib/emotion_weights.dart
flutter analyze
flutter test
cd ../atomic-habit
npm run test:all
npm run build
npm run validate
```
The generator writes the same learned feature weights to Dart and Javascript.
Flutter and web tests run the shared evaluation examples through actual
inference, including the abstention gate. All examples are original and
synthetic; the user may optionally curate more consented, non-sensitive
examples before retraining. Do not automatically collect private chat history.

## Conversation and pacing
The coach asks one relevant question or offers a small, practical choice.
Feelings remain tentative and session-only. After a few unrelated turns, the
context returns to normal. Explicit user requests (e.g., "speak slower",
"talk faster", "normal speed") adjust the session preference. Known emotional
disclosures pause a missed-task review; say "resume check-in" in Flutter or
"review my tasks" on the web to return. Task/project edits still require
the existing explicit confirmation. No task deadline changes for emotional or
voice preferences. Serious explicit safety concerns are treated separately
without automatically changing tasks.

Native FlutterTts .5 is normal pace on Android; the previous .96 was about
1.92x normal. New rates are .43–.52 by default, with bounded user adjustments,
slight pitch variation, sentence pauses and a longer listening window for
difficult feelings. Actual voice quality depends on the installed Android or
Windows speech engine; the app does not train a speech synthesis voice.
Web Speech uses equivalent normalized rates and pitch. Device permissions,
voice recognition availability and OS limitations still apply.

Version 1.7.0-dev.3 is a staging preview until CI build and physical-device
voice/call tests pass. Existing user identity, database, focus, reminders,
project/task CRUD and confirmation safeguards are retained.
