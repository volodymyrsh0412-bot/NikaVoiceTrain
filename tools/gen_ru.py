# -*- coding: utf-8 -*-
"""Начитка російським голосом Vosk TTS. Запуск: python gen_ru.py <речення> <тека> <номер голосу як у зразках>"""
import os
import sys
import time

import librosa
import numpy as np
import soundfile as sf
from vosk_tts import Model, Synth

SRC, OUT, WANT = sys.argv[1], sys.argv[2], int(sys.argv[3])
os.makedirs(os.path.join(OUT, "wavs"), exist_ok=True)
synth = Synth(Model(model_name="vosk-model-tts-ru-0.9-multi"))
lines = [s.strip() for s in open(SRC, encoding="utf-8") if s.strip()]
meta = []
t0 = time.time()
audio_s = 0.0
for i, s in enumerate(lines):
    try:
        tmp = os.path.join(OUT, "tmp.wav")
        synth.synth(s, tmp, speaker_id=WANT - 1)
        w, sr = sf.read(tmp, dtype="float32")
        if w.ndim > 1:
            w = w.mean(axis=1)
        if sr != 22050:
            w = librosa.resample(w, orig_sr=sr, target_sr=22050)
        peak = float(np.max(np.abs(w))) or 1.0
        w = w / peak * 0.9
        fn = "ru_%05d.wav" % i
        sf.write(os.path.join(OUT, "wavs", fn), w, 22050, subtype="PCM_16")
        audio_s += len(w) / 22050
        meta.append(fn + "|" + s.replace("|", " "))
    except Exception as e:  # noqa: BLE001
        print("пропущено", i, s, e, flush=True)
    if len(meta) % 100 == 0 and meta:
        print("готово", len(meta), "звуку %.0f с за %.0f с" % (audio_s, time.time() - t0), flush=True)
if os.path.exists(os.path.join(OUT, "tmp.wav")):
    os.remove(os.path.join(OUT, "tmp.wav"))
with open(os.path.join(OUT, "metadata.csv"), "w", encoding="utf-8") as f:
    f.write("\n".join(meta) + "\n")
print("речень", len(meta), "звуку %.1f хв" % (audio_s / 60))
