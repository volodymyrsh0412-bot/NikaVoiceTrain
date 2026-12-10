# -*- coding: utf-8 -*-
"""Kaggle: навчання легкого голосу Piper на записах голосу-вчителя (один голос за запуск).
Голос підставляє GitHub перед запуском (рядок VOICE). Усе, що треба забрати, лягає в /kaggle/working/out."""
import glob
import json
import os
import shutil
import subprocess
import sys
import tarfile
import time
import unicodedata
import zipfile

VOICE = "__VOICE__"
HOURS = float("__HOURS__")
EPOCHS = int("__EPOCHS__")
W = "/kaggle/working"
OUT = os.path.join(W, "out")
TMP = "/tmp/nv"
os.makedirs(OUT, exist_ok=True)
os.makedirs(TMP, exist_ok=True)
T0 = time.time()
LOG = open(os.path.join(OUT, "train-log.txt"), "a", encoding="utf-8")


def log(*a):
    s = "[%6.0f с] " % (time.time() - T0) + " ".join(str(x) for x in a)
    print(s, flush=True)
    LOG.write(s + "\n")
    LOG.flush()


def sh(cmd, check=True, cwd=None):
    log("$", cmd)
    p = subprocess.run(cmd, shell=True, cwd=cwd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    tail = p.stdout[-6000:]
    for line in tail.splitlines()[-60:]:
        LOG.write("    " + line + "\n")
    LOG.flush()
    print(tail, flush=True)
    if check and p.returncode != 0:
        raise SystemExit("команда впала: " + cmd)
    return p


def status(text):
    with open(os.path.join(OUT, "status.txt"), "w", encoding="utf-8") as f:
        f.write(text + "\n")
    log("СТАН:", text)


status("почалося: " + VOICE)
sh("nvidia-smi", check=False)

# ---- 1. Piper (piper1-gpl) для навчання
sh("apt-get update -qq && apt-get install -y -qq espeak-ng build-essential cmake ninja-build", check=False)
if not os.path.isdir("/tmp/p1"):
    sh("git clone --depth 1 https://github.com/OHF-Voice/piper1-gpl.git /tmp/p1")
sh("pip install -q -e '.[train]'", cwd="/tmp/p1")
sh("bash ./build_monotonic_align.sh", cwd="/tmp/p1", check=False)
sh("python setup.py build_ext --inplace", cwd="/tmp/p1", check=False)
sys.path.insert(0, "/tmp/p1/src")
MOD = "piper_tts"
if sh("python -c 'import piper_tts.train'", check=False).returncode != 0:
    MOD = "piper"
log("модуль навчання:", MOD)

# ---- 2. Записи цього голосу
data = None
for meta in glob.glob("/kaggle/input/**/metadata.csv", recursive=True):
    if os.path.basename(os.path.dirname(meta)) == VOICE:
        data = os.path.dirname(meta)
if data is None:
    for arc in glob.glob("/kaggle/input/**/%s.*" % VOICE, recursive=True):
        log("розпаковую", arc)
        dest = os.path.join(TMP, "data")
        os.makedirs(dest, exist_ok=True)
        if arc.endswith(".zip"):
            zipfile.ZipFile(arc).extractall(dest)
        elif ".tar" in arc:
            tarfile.open(arc).extractall(dest)
        for meta in glob.glob(dest + "/**/metadata.csv", recursive=True):
            data = os.path.dirname(meta)
        if data:
            break
if data is None:
    sh("find /kaggle/input -maxdepth 4 | head -50", check=False)
    status("ПОМИЛКА: немає записів для " + VOICE)
    raise SystemExit(1)
log("записи:", data, "файлів:", len(os.listdir(os.path.join(data, "wavs"))))

# Csv для Piper: «файл|текст». Для української текст — це фонеми IPA вчителя; незнайомі Piper знаки прибираються.
csv = os.path.join(TMP, VOICE + ".csv")
rows = [l.rstrip("\n") for l in open(os.path.join(data, "metadata.csv"), encoding="utf-8") if "|" in l]
phoneme_type = "espeak"
espeak = {"uk": "uk", "ru": "ru", "en": "en-us"}[VOICE]
if VOICE == "uk":
    phoneme_type = "text"
    from piper_tts.phoneme_ids import DEFAULT_PHONEME_ID_MAP as M  # noqa: E402
    gone = {}
    clean = []
    for r in rows:
        fn, ph = r.split("|", 1)
        keep = []
        for ch in unicodedata.normalize("NFD", ph):
            if ch in M:
                keep.append(ch)
            else:
                gone[ch] = gone.get(ch, 0) + 1
        clean.append(fn + "|" + "".join(keep))
    rows = clean
    log("знаки поза таблицею Piper (прибрано):", {("U+%04X" % ord(k)): v for k, v in gone.items()})
with open(csv, "w", encoding="utf-8") as f:
    f.write("\n".join(rows) + "\n")
log("рядків:", len(rows), "приклад:", rows[0])

# ---- 3. Початкова точка: готовий голос Piper середньої якості
from huggingface_hub import hf_hub_download, list_repo_files  # noqa: E402

# Version 6: piper-checkpoints is a DATASET repository on Hugging Face (as a model it answers 401/404).
REPO_TYPE = "dataset"
try:
    files = list_repo_files("rhasspy/piper-checkpoints", repo_type="dataset")
except Exception as e:  # noqa: BLE001
    log("як набір даних не вийшло:", e)
    REPO_TYPE = "model"
    files = list_repo_files("rhasspy/piper-checkpoints")
log("файлів у piper-checkpoints:", len(files))
want = {"uk": ["ru/ru_RU/irina/medium", "ru/ru_RU/"], "ru": ["ru/ru_RU/irina/medium", "ru/ru_RU/"],
        "en": ["en/en_US/lessac/medium", "en/en_US/"]}[VOICE]
ckpt = None
for pref in want:
    c = [f for f in files if f.startswith(pref) and f.endswith(".ckpt") and "medium" in f]
    if c:
        ckpt = hf_hub_download("rhasspy/piper-checkpoints", sorted(c)[-1], repo_type=REPO_TYPE)
        break
log("початкова точка:", ckpt)
if ckpt is None:
    status("ПОМИЛКА: не знайдено початкової точки")
    raise SystemExit(1)

# ---- 4. Навчання
root = os.path.join(TMP, "run")
cfg = os.path.join(OUT, "nika-%s.onnx.json" % VOICE)
hh = int(HOURS)
mm = int(round((HOURS - hh) * 60))
cmd = ("python -m {mod}.train fit --data.voice_name nika_{v} --data.csv_path {csv} --data.audio_dir {wavs} "
       "--model.sample_rate 22050 --data.espeak_voice {esp} --data.phoneme_type {pt} --data.cache_dir {cache} "
       "--data.config_path {cfg} --data.batch_size 24 --model.warmstart_ckpt {ckpt} "
       "--trainer.max_epochs {ep} --trainer.max_time 00:{hh:02d}:{mm:02d}:00 --trainer.accelerator gpu "
       "--trainer.devices 1 --trainer.default_root_dir {root} --trainer.check_val_every_n_epoch 25 "
       "--trainer.enable_progress_bar false").format(
    mod=MOD, v=VOICE, csv=csv, wavs=os.path.join(data, "wavs"), esp=espeak, pt=phoneme_type,
    cache=os.path.join(TMP, "cache"), cfg=cfg, ckpt=ckpt, ep=EPOCHS, hh=hh, mm=mm, root=root)
status("навчання: " + VOICE)
p = sh(cmd, check=False)

# ---- 5. Остання точка, модель ONNX, зразки
cks = sorted(glob.glob(root + "/**/last.ckpt", recursive=True), key=os.path.getmtime)
if not cks:
    cks = sorted(glob.glob(root + "/**/*.ckpt", recursive=True), key=os.path.getmtime)
if not cks:
    status("ПОМИЛКА: навчання не дало жодної точки (див. train-log.txt)")
    raise SystemExit(1)
last = cks[-1]
log("точка:", last)
shutil.copy(last, os.path.join(OUT, "nika-%s.ckpt" % VOICE))
onnx = os.path.join(OUT, "nika-%s.onnx" % VOICE)
sh("python -m {mod}.train.export_onnx --checkpoint {c} --output-file {o}".format(mod=MOD, c=last, o=onnx))
if not os.path.exists(cfg):
    for c in glob.glob(TMP + "/**/config.json", recursive=True):
        shutil.copy(c, cfg)

SAMPLES = {
    "uk": ["Привіт! Це новий голос Ніки.", "Сьогодні восьмого грудня, на вулиці трохи холодно.",
           "Нове повідомлення від Олени: зателефонуй мені, будь ласка."],
    "ru": ["Привет! Это новый голос Ники.", "Сегодня восьмое декабря, на улице немного холодно.",
           "Новое сообщение от Елены: перезвони мне, пожалуйста."],
    "en": ["Hello! This is the new voice of Nika.", "Today is December eighth, it is a little cold outside.",
           "New message from Helen: call me back, please."],
}[VOICE]
try:
    import wave

    from piper_tts import PiperVoice  # noqa: E402

    pv = PiperVoice.load(onnx, config_path=cfg)
    texts = SAMPLES
    if VOICE == "uk":
        # The uk voice reads phonemes: the same front as the teacher (stress, IPA), else phonemes from the records.
        try:
            sh("pip install -q git+https://github.com/patriotyk/ukrainian-word-stress git+https://github.com/patriotyk/ipa-uk")
            import re as _re

            from ipa_uk import ipa as _ipa
            from ukrainian_word_stress import Stressifier, StressSymbol

            _st = Stressifier(stress_symbol=StressSymbol.CombiningAcuteAccent)

            def _front(t):
                t = unicodedata.normalize("NFKC", t.strip().replace('"', ""))
                t = _re.sub(r"[\u2010-\u2015\u2212]", "-", t)
                return t.replace(" - ", ": ")

            texts = []
            for t in SAMPLES:
                ph = unicodedata.normalize("NFD", _ipa(_st(_front(t)))).replace("\u0361", "").replace("\u035c", "")
                texts.append("".join(ch for ch in ph if ch in M))
        except Exception as e:  # noqa: BLE001
            log("наголоси для зразків не вийшли:", e)
            texts = [r.split("|", 1)[1] for r in rows[-3:]]
    for i, t in enumerate(texts):
        with wave.open(os.path.join(OUT, "zrazok-%s-%d.wav" % (VOICE, i + 1)), "wb") as wf:
            pv.synthesize_wav(t, wf)
    log("зразки готові")
except Exception as e:  # noqa: BLE001
    log("зразки не вийшли:", e)
json.dump({"voice": VOICE, "seconds": int(time.time() - T0), "checkpoint": os.path.basename(last)},
          open(os.path.join(OUT, "done.json"), "w"))
status("ГОТОВО: " + VOICE)
