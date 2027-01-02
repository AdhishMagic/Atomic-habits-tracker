# Emotional Coach v2: human-labelled training and dialogue policy

This update uses two small local text classifiers. The coaching-domain
classifier from V1 remains useful for direct self-reports, including tiredness.
The complementary research classifier uses actual human-annotated text with
word, word-pair and character n-gram features, balanced logistic regression,
and quantized integer coefficients. It does not generate conversational text
and it does not identify someone's real emotional state with certainty.

## Source, licensing and reproducibility

- Dora Demszky et al. (2020), **GoEmotions: A Dataset of Fine-Grained
  Emotions**, ACL 2020. [Paper](https://research.google/pubs/goemotions-a-dataset-of-fine-grained-emotions/).
- Official [Google Research repository and dataset](https://github.com/google-research/google-research/tree/master/goemotions).
  Dataset is [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/);
  attribution is preserved here and in generated model files.
- Changes: map emotion classes into six broad groups, exclude conflicting or
  unmapped labels, train logistic regression from word/character features,
  quantize coefficients and gate confidence. Fatigue remains covered by
  the synthetic coaching-domain model because it has no dedicated human label.
- Original comments and identifiers are not included in the app or repository.
  Only aggregate token coefficients and evaluation counts are shipped. The
  public dataset is not representative of everyone, so output can be biased
  or incorrect. No private Spidey conversations were used.

Download the official split files into a separate local directory (not
the project or a user-data directory). The SHA-256 digests recorded in
`human_model_metrics.json` identify the exact files used:

```powershell
$dir = Join-Path $env:TEMP "spidey-goemotions"
New-Item -ItemType Directory -Force $dir | Out-Null
foreach ($f in @("train.tsv","dev.tsv","test.tsv","emotions.txt")) {
  Invoke-WebRequest "https://raw.githubusercontent.com/google-research/google-research/master/goemotions/data/$f" -OutFile (Join-Path $dir $f)
}
python -m pip install numpy==2.3.5 scikit-learn==1.8.0
python coach-training/train_human.py --data-dir $dir
cd flutter_app
dart format lib/human_emotion_weights.dart
flutter analyze
flutter test
cd ../atomic-habit
npm run test:all
npm run build
npm run validate
```

The training script uses official train/dev/test partitions. It chooses a
conservative abstention threshold on development only and reports the
official held-out metrics for the quantized model. Neither CI nor the
app requires a dataset download, Python, an AI API key, or a remote model.

## Measured results

- 43,410 official training rows; 39,153 retained as single broad-class examples.
- 4,892 retained dev examples; 4,921 held-out test examples.
- On the six-class test subset: 60.05% top-1 accuracy, 0.5378 macro F1.
- The development-calibrated threshold (0.80 predicted probability, 0.18
  top-two margin) accepts 44.2% of held-out examples, of which **75.63%**
  are correct. It abstains on the rest. This is not a real-world coaching
  accuracy guarantee. The in-app hybrid additionally checks explicit
  self-disclosure, negation and task/research guardrails.
- V1's separate 21 original synthetic regression phrases still pass.

## More natural interaction

The response policy retains the user's disclosed topic (work, study, coding,
rest, relationships, money, travel or health) for a bounded in-memory
conversation, reflects specific stated situations, and alternates useful
questions with brief acknowledgements. It avoids treating ordinary messages,
negated emotions, or task titles as declarations of feeling.
"Just listen", "let me vent", and "no more questions" pause task check-ins
and discard any unconfirmed proposal without changing data. "Give me advice"
switches to a concrete small suggestion; actual CRUD still requires explicit
confirmation. The coach is not a medical professional or emotional
substitute for human support.

Speech groups short sentences into natural single utterances, adjusts pace
and pitch modestly, keeps longer listening windows when feelings are difficult,
and prefers high-quality installed English (especially Indian-English)
Android voices that explicitly declare no network requirement. Actual voice
availability, fidelity and speech recognition depend on the device service.
There is no voice cloning or training of an audio synthesis network.

Preview version: 1.7.0-dev.4. Existing production data, authentication,
full-screen calls, scheduling and confirmation safeguards are unchanged.
