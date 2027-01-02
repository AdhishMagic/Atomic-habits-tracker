# EDITH v4: human-labelled conversational intent + Android call microphone

The local text understanding layer uses Larson et al., **An Evaluation Dataset
for Intent Classification and Out-of-Scope Prediction** (EMNLP 2019),
[paper](https://aclanthology.org/D19-1131/) and
[official dataset](https://github.com/clinc/oos-eval), distributed under
[CC BY 3.0 Unported](https://creativecommons.org/licenses/by/3.0/).
The original license is included beside this file.

The model maps relevant public intent labels to supported personal-tracker
read-only and conversational categories and treats unrelated labels as
out-of-scope. It trains balanced logistic regression on word/character
n-grams, quantizes coefficients, and uses confidence rejection. The original
183 synthetic examples and new personal-planner paraphrases supplement the
public corpus. No real user chat, raw public text or comment identifiers
are included in the distributed app. Only aggregate weights and metrics ship.

15,100 public training examples (3,200 selected supported-intent examples
and 11,900 out-of-scope examples), plus 250 original local examples.
Official held-out 5,500-example split: **92.78% overall** including rejection
class; **92.5% supported-intent top-label accuracy** (960 examples);
88.62% accuracy among 905 accepted predictions, 85.21% supported coverage,
1.92% false acceptance on out-of-scope examples. The threshold was selected
on validation only. These are benchmark metrics for the classifier, not
a promise of general conversation quality. Explicit safety/action/consent
guards further restrict in-app behavior; no classifier authorizes writes.

Reproduce locally by downloading
https://raw.githubusercontent.com/clinc/oos-eval/master/data/data_full.json
outside the repository, then running:
```
python coach-training/train_clinc.py --data /path/to/data_full.json
cd flutter_app
dart format lib/clinc_intent_weights.dart
flutter analyze
flutter test
```
The SHA-256 of the exact dataset and detailed held-out metrics are recorded
in clinc_intent_metrics.json. The app and CI use the generated weights without
retraining or paid AI keys.

The screenshot conversation now works as a read-only multi-turn exchange:
"fine" -> "Shall we plan today's priorities?" -> "yes" -> actual tracker plan.
"plan for the day" and human-trained schedule/task-list paraphrases select the
same read-only task planning engine. Short acknowledgements and repeats are
context-aware. No automatic task creation, completion or deadline change.

## Android call microphone

The normal chat dictation worked on the reported phone while Android's call
recognizer reported error_client. Connected Android calls now use an
independent platform SpeechRecognizer for each turn, with a unique session
ID, a foreground/keyguard and microphone permission check, actual
onReadyForSpeech status, partial/final results and destruction after every
turn. Late events from destroyed recognizers are discarded. Client/busy
errors retry with fresh recognizers and system locale; persistent failure
falls back to the same recognizer used in normal chat, with controlled
retries. Audio output finishes before listening restarts, with a handoff
delay; TTS is never allowed to run concurrently with capture in the call.
Mute, private lock screen, background and hang-up destroy active native
capture. Normal chat on Android and existing Windows behavior are preserved.
No background microphone or extra dangerous permission was added. Android's
system speech service may use network audio processing, as it did previously.

Automated tests mock actual platform events, error_client retries and stale
session rejection, and exercise the exact screenshot's typed dialogue.
Physical handset verification is still required. Preview v1.7.0-dev.6.
