"""Train a selective local emotion classifier from GoEmotions official splits.

No user messages are collected. Raw comments stay outside the repo. The
runtime artifacts contain only aggregate quantized token coefficients.
Requires Python 3 with numpy/scikit-learn.
"""
import argparse
import csv
import hashlib
import json
import re
from pathlib import Path

import numpy as np
from sklearn.feature_extraction.text import CountVectorizer
from sklearn.linear_model import LogisticRegression
from sklearn.metrics import accuracy_score, f1_score, classification_report

ROOT = Path(__file__).resolve().parents[1]
LABELS = ('happy', 'sad', 'stressed', 'frustrated', 'unsure', 'neutral')
GROUPS = {
    'happy': 'admiration amusement approval caring excitement gratitude joy love optimism pride relief',
    'sad': 'disappointment embarrassment grief remorse sadness',
    'stressed': 'fear nervousness',
    'frustrated': 'anger annoyance disapproval disgust',
    'unsure': 'confusion curiosity realization surprise',
    'neutral': 'neutral',
}
MAPPING = {e: k for k, v in GROUPS.items() for e in v.split()}
SCALE = 100

def terms(text):
    words = re.findall(r'[a-z]+', text.lower().replace("'", '').replace('’', ''))
    features = set(words + [a + '_' + b for a, b in zip(words, words[1:])])
    for word in words:
        if len(word) < 4:
            continue
        padded = '_' + word + '_'
        for n in (3, 4):
            features.update('c' + str(n) + ':' + padded[i:i+n] for i in range(len(padded)-n+1))
    return features

def load(file, emotion_names):
    texts, labels = [], []
    with file.open(encoding='utf-8', newline='') as f:
        for row in csv.reader(f, delimiter='\t', quoting=csv.QUOTE_NONE):
            if len(row) != 3:
                continue
            mapped = {MAPPING.get(emotion_names[int(i)]) for i in row[1].split(',')}
            # Keep examples with one unambiguous broad label; do not turn mixed
            # feelings or an unmapped emotion into a false single label.
            if len(mapped) != 1 or None in mapped:
                continue
            texts.append(row[0])
            labels.append(mapped.pop())
    return texts, labels

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--data-dir', type=Path, required=True)
    parser.add_argument('--max-features', type=int, default=8000)
    args = parser.parse_args()
    data = args.data_dir
    names = (data/'emotions.txt').read_text().splitlines()
    train_x, train_y = load(data/'train.tsv', names)
    dev_x, dev_y = load(data/'dev.tsv', names)
    test_x, test_y = load(data/'test.tsv', names)
    vectorizer = CountVectorizer(analyzer=terms, binary=True, min_df=8, max_features=args.max_features)
    X = vectorizer.fit_transform(train_x)
    classifier = LogisticRegression(C=1.0, class_weight='balanced', max_iter=200, random_state=27)
    classifier.fit(X, train_y)
    classes = list(classifier.classes_)
    weights = np.rint(classifier.coef_ * SCALE).astype(int)
    bias = np.rint(classifier.intercept_ * SCALE).astype(int)
    def outcome(xs, ys, threshold=.60, gap=.18):
        scores = (vectorizer.transform(xs) @ weights.T + bias) / SCALE
        probs = np.exp(scores - scores.max(axis=1, keepdims=True))
        probs /= probs.sum(axis=1, keepdims=True)
        best = probs.argmax(axis=1)
        pred = np.array(classes)[best]
        sorted_p = np.sort(probs, axis=1)
        accepted = (sorted_p[:, -1] >= threshold) & ((sorted_p[:, -1]-sorted_p[:, -2]) >= gap)
        return {
            'rows':len(ys), 'accuracy':round(float(accuracy_score(ys,pred)),4),
            'macro_f1':round(float(f1_score(ys,pred,average='macro')),4),
            'selective_coverage':round(float(accepted.mean()),4),
            'selective_accuracy':round(float(accuracy_score(np.array(ys)[accepted],pred[accepted])),4) if accepted.any() else None,
        }
    # Select the most inclusive threshold attaining at least 75% correctness
    # among accepted predictions on *development* only. Evaluate official test
    # afterwards; low-confidence predictions abstain.
    gap = .18
    candidates = [(t, outcome(dev_x, dev_y, t, gap)) for t in [.60,.65,.70,.75,.80,.85,.90,.95]]
    passing = [(t,r) for t,r in candidates if (r['selective_accuracy'] or 0) >= .75]
    threshold = max(passing, key=lambda p: p[1]['selective_coverage'])[0] if passing else .95
    mapping = {k: sorted(v.split()) for k,v in GROUPS.items()}
    report = {
      'dataset':'GoEmotions (Demszky et al., 2020), CC BY 4.0',
      'source':'https://github.com/google-research/google-research/tree/master/goemotions',
      'paper':'https://research.google/pubs/goemotions-a-dataset-of-fine-grained-emotions/',
      'license':'https://creativecommons.org/licenses/by/4.0/',
      'source_sha256':{n:hashlib.sha256((data/n).read_bytes()).hexdigest() for n in ['train.tsv','dev.tsv','test.tsv','emotions.txt']},
      'raw_train_rows':sum(1 for _ in (data/'train.tsv').open(encoding='utf-8')),
      'mapped_train_rows':len(train_y),'classes':classes,'mapping':mapping,
      'features':len(vectorizer.vocabulary_),'scale':SCALE,'threshold':threshold,'margin':gap,
      'dev':outcome(dev_x,dev_y,threshold,gap),'test':outcome(test_x,test_y,threshold,gap),
      'sklearn_version':__import__('sklearn').__version__,
      'numpy_version':np.__version__,
    }
    model = {
        'labels':classes,'scale':SCALE,'threshold':threshold,'margin':gap,
        'bias':bias.tolist(),
        'weights':{k:weights[:,i].tolist() for k,i in sorted(vectorizer.vocabulary_.items())},
    }
    # Pruned, aggregate coefficients only; no original comment text or IDs.
    (ROOT/'atomic-habit/worker/human_emotion_weights.js').write_text(
        '// Generated from GoEmotions (CC BY 4.0); attribution: coach-training/HUMAN_MODEL.md\n'
        +'export const humanEmotionWeights='+json.dumps(model,separators=(',',':'))+';\n',encoding='utf-8')
    lines=['// Generated from GoEmotions (CC BY 4.0); attribution: coach-training/HUMAN_MODEL.md',
        'const humanEmotionLabels = <String>'+json.dumps(classes)+';',
        f'const humanEmotionScale = {SCALE};',
        f'const humanEmotionThreshold = {threshold};',
        f'const humanEmotionMargin = {gap};',
        'const humanEmotionBias = <int>'+json.dumps(bias.tolist())+';',
        'const humanEmotionWeights = <String, List<int>>{']
    lines += ['  '+json.dumps(k)+': <int>'+json.dumps(v)+',' for k,v in model['weights'].items()]
    lines += ['};','']
    (ROOT/'flutter_app/lib/human_emotion_weights.dart').write_text('\n'.join(lines),encoding='utf-8')
    (ROOT/'coach-training/human_model_metrics.json').write_text(json.dumps(report,indent=2)+'\n',encoding='utf-8')
    print(json.dumps(report,indent=2))

if __name__=='__main__':
    main()
