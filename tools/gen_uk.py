# -*- coding: utf-8 -*-
"""Начитка українським голосом StyleTTS2 (номер як у зразках). Запуск: python gen_uk.py <речення> <тека> <номер голосу> <частина> <частин>
Пише wavs/*.wav (22050 Гц, моно, 16 біт) і metadata.csv: «файл|фонеми IPA» (саме те, що читав вчитель)."""
import glob
import os
import sys
import time
import unicodedata

import librosa
import numpy as np
import soundfile as sf
import torch

sys.path.insert(0, os.path.dirname(__file__))
from common import front, log, model, stressifier  # noqa: E402
from huggingface_hub import snapshot_download  # noqa: E402
from ipa_uk import ipa  # noqa: E402

SRC, OUT, WANT, PART, PARTS = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4]), int(sys.argv[5])
os.makedirs(os.path.join(OUT, "wavs"), exist_ok=True)


def to_vec(obj):
    if isinstance(obj, dict):
        for v in obj.values():
            r = to_vec(v)
            if r is not None:
                return r
        return None
    if isinstance(obj, (list, tuple)):
        for v in obj:
            r = to_vec(v)
            if r is not None:
                return r
        return None
    if hasattr(obj, "detach"):
        return obj.detach().float().cpu().numpy().reshape(-1)
    return None


space = snapshot_download("patriotyk/styletts2-ukrainian", repo_type="space", allow_patterns=["voices/*"])
n = 0
style = None
for p in sorted(glob.glob(os.path.join(space, "voices", "*.pt"))):
    name = unicodedata.normalize("NFC", os.path.splitext(os.path.basename(p))[0])
    try:
        obj = torch.load(p, map_location="cpu", weights_only=False)
    except TypeError:
        obj = torch.load(p, map_location="cpu")
    vec = to_vec(obj)
    if vec is None or vec.size != 256:
        continue
    n += 1
    if n == WANT:
        style = torch.tensor(vec, dtype=torch.float32).reshape(1, 256)
        log("голос", n, name)
        break
if style is None:
    raise SystemExit("немає голосу номер %d" % WANT)

m = model()
st = stressifier()
lines = [s.strip() for s in open(SRC, encoding="utf-8") if s.strip()]
meta = []
t0 = time.time()
audio_s = 0.0
for i, s in enumerate(lines):
    if i % PARTS != PART:
        continue
    try:
        ph = ipa(st(front(s)))
        toks = m.tokenizer.encode(ph)
        with torch.no_grad():
            w = m(toks, speed=1.0, s_prev=style).detach().cpu().numpy().reshape(-1).astype(np.float32)
        w = librosa.resample(w, orig_sr=24000, target_sr=22050)
        peak = float(np.max(np.abs(w))) or 1.0
        w = w / peak * 0.9
        fn = "uk_%05d.wav" % i
        sf.write(os.path.join(OUT, "wavs", fn), w, 22050, subtype="PCM_16")
        audio_s += len(w) / 22050
        ph_train = unicodedata.normalize("NFD", ph).replace("\u0361", "").replace("\u035c", "").replace("|", " ").replace("\n", " ")
        meta.append(fn + "|" + ph_train)
    except Exception as e:  # noqa: BLE001
        log("пропущено", i, s, e)
    if len(meta) % 25 == 0 and meta:
        log("готово", len(meta), "звуку %.0f с за %.0f с" % (audio_s, time.time() - t0))
with open(os.path.join(OUT, "metadata.csv"), "w", encoding="utf-8") as f:
    f.write("\n".join(meta) + "\n")
log("частина", PART, "речень", len(meta), "звуку %.1f хв" % (audio_s / 60))
