# -*- coding: utf-8 -*-
"""Начитка англійським голосом Kokoro-82M. Запуск: python gen_en.py <речення> <тека> <голос, напр. af_nicole>"""
import os
import sys
import time

import librosa
import numpy as np
import soundfile as sf
from kokoro import KPipeline

SRC, OUT, VOICE = sys.argv[1], sys.argv[2], sys.argv[3]
os.makedirs(os.path.join(OUT, "wavs"), exist_ok=True)
pipe = KPipeline(lang_code=VOICE[0], repo_id="hexgrad/Kokoro-82M")
lines = [s.strip() for s in open(SRC, encoding="utf-8") if s.strip()]
meta = []
t0 = time.time()
audio_s = 0.0
for i, s in enumerate(lines):
    try:
        parts = [np.asarray(a, dtype=np.float32).reshape(-1) for _, _, a in pipe(s, voice=VOICE, speed=1.0)]
        w = librosa.resample(np.concatenate(parts), orig_sr=24000, target_sr=22050)
        peak = float(np.max(np.abs(w))) or 1.0
        w = w / peak * 0.9
        fn = "en_%05d.wav" % i
        sf.write(os.path.join(OUT, "wavs", fn), w, 22050, subtype="PCM_16")
        audio_s += len(w) / 22050
        meta.append(fn + "|" + s.replace("|", " "))
    except Exception as e:  # noqa: BLE001
        print("пропущено", i, s, e, flush=True)
    if len(meta) % 100 == 0 and meta:
        print("готово", len(meta), "звуку %.0f с за %.0f с" % (audio_s, time.time() - t0), flush=True)
with open(os.path.join(OUT, "metadata.csv"), "w", encoding="utf-8") as f:
    f.write("\n".join(meta) + "\n")
print("речень", len(meta), "звуку %.1f хв" % (audio_s / 60))
