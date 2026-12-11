# -*- coding: utf-8 -*-
"""Kaggle: один голос Piper на три мови (українська, російська, англійська) тембром англійського голосу (af_nicole).
1) Беремо вже начитані записи з набору nika-voice-data (uk — StyleTTS, ru — Vosk, en — Kokoro af_nicole).
2) Українські й російські записи переводимо в тембр англійського голосу (OpenVoice V2, ліцензія MIT);
   перед цим підганяємо висоту голосу до англійського (бо український вчитель — чоловічий).
3) Навчаємо одну модель Piper: знаки вимови для кожної мови — ті самі, що дає Ніка TTS (uk — IPA словника,
   ru і en — espeak, як у голосів nika-ru і nika-en).
Усе, що треба забрати, лягає в /kaggle/working/out."""
import glob
import importlib
import json
import os
import random
import shutil
import subprocess
import sys
import tarfile
import time
import types
import unicodedata
import zipfile

VOICE = "__VOICE__"
HOURS = float("__HOURS__")
EPOCHS = int("__EPOCHS__")
LANGS = ["uk", "ru", "en"]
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


def fail(text):
    status("ПОМИЛКА: " + text)
    json.dump({"voice": VOICE, "error": text}, open(os.path.join(OUT, "done.json"), "w"))
    raise SystemExit(1)


status("почалося: один голос на три мови")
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


def first_module(names):
    for n in names:
        try:
            return importlib.import_module(n)
        except Exception as e:  # noqa: BLE001
            log("немає модуля", n, ":", e)
    return None


ids_mod = first_module([MOD + ".phoneme_ids", "piper.phoneme_ids", "piper_tts.phoneme_ids"])
if ids_mod is None:
    fail("немає таблиці знаків Piper")
M = ids_mod.DEFAULT_PHONEME_ID_MAP

# Знаки вимови espeak — так само, як їх рахує Piper (голоси nika-ru і nika-en, а з ними й Ніка TTS).
esp_mod = first_module([MOD + ".phonemize_espeak", "piper.phonemize_espeak", "piper_tts.phonemize_espeak"])
ESPEAK = None
if esp_mod is not None:
    try:
        ESPEAK = esp_mod.EspeakPhonemizer(esp_mod.ESPEAK_DATA_DIR) if hasattr(esp_mod, "ESPEAK_DATA_DIR") \
            else esp_mod.EspeakPhonemizer()
    except Exception as e:  # noqa: BLE001
        log("EspeakPhonemizer не створився:", e)
ESP_VOICE = {"ru": "ru", "en": "en-us"}


def espeak_phonemes(lang, text):
    if ESPEAK is not None:
        sents = ESPEAK.phonemize(ESP_VOICE[lang], text)
        return " ".join("".join(s) for s in sents if s)
    # Запасний шлях: програма espeak-ng (вимова може трохи відрізнятися від Piper).
    p = subprocess.run(["espeak-ng", "-q", "--ipa", "-v", ESP_VOICE[lang], text], stdout=subprocess.PIPE, text=True)
    return " ".join(p.stdout.split())


def keep_known(ph, gone):
    keep = []
    for ch in unicodedata.normalize("NFD", ph):
        if ch in M:
            keep.append(ch)
        else:
            gone[ch] = gone.get(ch, 0) + 1
    return "".join(keep)


if ESPEAK is None:
    log("УВАГА: беру вимову з програми espeak-ng, а не з Piper")

# ---- 2. Записи трьох мов з набору nika-voice-data
def find_data(lang):
    for meta in glob.glob("/kaggle/input/**/metadata.csv", recursive=True):
        if os.path.basename(os.path.dirname(meta)) == lang:
            return os.path.dirname(meta)
    for arc in glob.glob("/kaggle/input/**/%s.*" % lang, recursive=True):
        log("розпаковую", arc)
        dest = os.path.join(TMP, "data-" + lang)
        os.makedirs(dest, exist_ok=True)
        if arc.endswith(".zip"):
            zipfile.ZipFile(arc).extractall(dest)
        elif ".tar" in arc:
            tarfile.open(arc).extractall(dest)
        for meta in glob.glob(dest + "/**/metadata.csv", recursive=True):
            return os.path.dirname(meta)
    return None


DATA = {}
ROWS = {}
for lang in LANGS:
    d = find_data(lang)
    if d is None:
        sh("find /kaggle/input -maxdepth 4 | head -50", check=False)
        fail("немає записів мови " + lang + " у наборі nika-voice-data")
    rows = [l.rstrip("\n") for l in open(os.path.join(d, "metadata.csv"), encoding="utf-8") if "|" in l]
    rows = [r for r in rows if os.path.exists(os.path.join(d, "wavs", r.split("|", 1)[0]))]
    DATA[lang] = d
    ROWS[lang] = rows
    log("записи", lang, ":", d, "рядків:", len(rows))
    if len(rows) < 200:
        fail("замало записів мови %s: %d" % (lang, len(rows)))

# ---- 3. Тембр англійського голосу для української й російської
import librosa  # noqa: E402
import numpy as np  # noqa: E402
import soundfile as sf  # noqa: E402
import torch  # noqa: E402

DEV = "cuda:0" if torch.cuda.is_available() else "cpu"
ALL = os.path.join(TMP, "all", "wavs")
os.makedirs(ALL, exist_ok=True)
status("перетворення тембру")
sh("git clone --depth 1 https://github.com/myshell-ai/OpenVoice.git /tmp/ov", check=False)
if not os.path.isdir("/tmp/ov/openvoice"):
    fail("не вдалося завантажити OpenVoice")
sys.path.insert(0, "/tmp/ov")
# Для перетворення тембру текстова частина OpenVoice і водяний знак не потрібні: заглушки замість них.
_txt = types.ModuleType("openvoice.text")
_txt.text_to_sequence = lambda *a, **k: []
sys.modules["openvoice.text"] = _txt


class _NoMark:
    def to(self, *a, **k):
        return self


_wm = types.ModuleType("wavmark")
_wm.load_model = lambda *a, **k: _NoMark()
sys.modules["wavmark"] = _wm
from huggingface_hub import hf_hub_download  # noqa: E402
from openvoice import mel_processing  # noqa: E402
from openvoice.api import ToneColorConverter  # noqa: E402

conv_cfg = conv_ckpt = None
for repo, base in (("myshell-ai/OpenVoiceV2", "converter/"), ("myshell-ai/OpenVoice", "checkpoints/converter/")):
    try:
        conv_cfg = hf_hub_download(repo, base + "config.json")
        conv_ckpt = hf_hub_download(repo, base + "checkpoint.pth")
        log("перетворювач:", repo)
        break
    except Exception as e:  # noqa: BLE001
        log("перетворювач", repo, "не завантажився:", e)
if conv_ckpt is None:
    fail("не вдалося завантажити перетворювач тембру OpenVoice")
try:
    tc = ToneColorConverter(conv_cfg, device=DEV, enable_watermark=False)
except TypeError:
    tc = ToneColorConverter(conv_cfg, device=DEV)
tc.watermark_model = None
tc.load_ckpt(conv_ckpt)
SR_CONV = tc.hps.data.sampling_rate
log("частота перетворювача:", SR_CONV)


def convert_one(src_path, src_se, tgt_se, tau=0.3):
    """Тембр src -> tgt; звук із частотою SR_CONV."""
    hps = tc.hps
    with torch.no_grad():
        audio, _ = librosa.load(src_path, sr=hps.data.sampling_rate)
        y = torch.FloatTensor(audio).to(DEV).unsqueeze(0)
        spec = mel_processing.spectrogram_torch(y, hps.data.filter_length, hps.data.sampling_rate,
                                                hps.data.hop_length, hps.data.win_length, center=False).to(DEV)
        spec_lengths = torch.LongTensor([spec.size(-1)]).to(DEV)
        out = tc.model.voice_conversion(spec, spec_lengths, sid_src=src_se, sid_tgt=tgt_se, tau=tau)[0][0, 0]
        return out.data.cpu().float().numpy()


def median_f0(paths):
    vals = []
    for p in paths:
        try:
            y, sr = librosa.load(p, sr=16000)
            f0, vf, _ = librosa.pyin(y, fmin=60, fmax=500, sr=sr)
            f0 = f0[vf & ~np.isnan(f0)]
            if f0.size:
                vals.append(float(np.median(f0)))
        except Exception as e:  # noqa: BLE001
            log("висота не визначилась:", p, e)
    return float(np.median(vals)) if vals else 0.0


def save22(path, w, sr):
    if sr != 22050:
        w = librosa.resample(w, orig_sr=sr, target_sr=22050)
    peak = float(np.max(np.abs(w))) or 1.0
    sf.write(path, (w / peak * 0.9).astype(np.float32), 22050, subtype="PCM_16")


random.seed(7)
en_paths = [os.path.join(DATA["en"], "wavs", r.split("|", 1)[0]) for r in ROWS["en"]]
ref = random.sample(en_paths, min(60, len(en_paths)))
tgt_se = tc.extract_se(ref)
f0_tgt = median_f0(ref[:20])
log("англійський голос: висота %.0f Гц" % f0_tgt)
for p in en_paths:
    shutil.copy(p, os.path.join(ALL, os.path.basename(p)))

import torchaudio  # noqa: E402

for lang in ("uk", "ru"):
    status("перетворення тембру: " + lang)
    paths = [os.path.join(DATA[lang], "wavs", r.split("|", 1)[0]) for r in ROWS[lang]]
    f0_src = median_f0(random.sample(paths, min(20, len(paths))))
    steps = 0
    if f0_src > 0 and f0_tgt > 0:
        steps = int(max(-12, min(12, round(12 * np.log2(f0_tgt / f0_src)))))
    log("%s: висота %.0f Гц, зсув %d півтонів" % (lang, f0_src, steps))
    # Крок А: висота голосу як в англійського (якщо різниця від 1 півтону).
    shifted = os.path.join(TMP, "shift-" + lang)
    os.makedirs(shifted, exist_ok=True)
    src_list = []
    for p in paths:
        q = os.path.join(shifted, os.path.basename(p))
        if abs(steps) >= 1:
            y, sr = sf.read(p, dtype="float32")
            if y.ndim > 1:
                y = y.mean(axis=1)
            t = torch.from_numpy(y).to(DEV).unsqueeze(0)
            with torch.no_grad():
                t = torchaudio.functional.pitch_shift(t, sr, steps)
            z = t.squeeze(0).cpu().numpy()
            z = z / (float(np.max(np.abs(z))) or 1.0) * 0.9
            sf.write(q, z, sr, subtype="PCM_16")
        else:
            shutil.copy(p, q)
        src_list.append(q)
    # Крок Б: тембр.
    src_se = tc.extract_se(random.sample(src_list, min(60, len(src_list))))
    ok = 0
    for i, q in enumerate(src_list):
        try:
            w = convert_one(q, src_se, tgt_se)
            save22(os.path.join(ALL, os.path.basename(q)), w, SR_CONV)
            ok += 1
        except Exception as e:  # noqa: BLE001
            log("не перетворився:", q, e)
        if i < 2 and os.path.exists(os.path.join(ALL, os.path.basename(q))):
            shutil.copy(os.path.join(ALL, os.path.basename(q)), os.path.join(OUT, "peretvorennya-%s-%d.wav" % (lang, i + 1)))
        if (i + 1) % 200 == 0:
            log(lang, "перетворено", i + 1, "з", len(src_list))
    log(lang, "перетворено всього:", ok)
    if ok < 200:
        fail("перетворення тембру не вийшло для " + lang)
    shutil.rmtree(shifted, ignore_errors=True)
del tc
torch.cuda.empty_cache()

# ---- 4. Один csv для трьох мов: «файл|знаки вимови»
csv = os.path.join(TMP, "multi.csv")
gone = {}
rows = []
for lang in LANGS:
    n = 0
    for r in ROWS[lang]:
        fn, txt = r.split("|", 1)
        if not os.path.exists(os.path.join(ALL, fn)):
            continue
        ph = txt if lang == "uk" else espeak_phonemes(lang, txt)
        ph = keep_known(ph, gone)
        if len(ph) < 2:
            continue
        rows.append(fn + "|" + ph)
        n += 1
        if n <= 2:
            log("приклад", lang, ":", fn + "|" + ph)
    log("рядків", lang, ":", n)
log("знаки поза таблицею Piper (прибрано):", {("U+%04X" % ord(k)): v for k, v in gone.items()})
random.shuffle(rows)
with open(csv, "w", encoding="utf-8") as f:
    f.write("\n".join(rows) + "\n")
log("рядків усього:", len(rows))

# ---- 5. Початкова точка: англійський голос Piper середньої якості
from huggingface_hub import list_repo_files  # noqa: E402

REPO_TYPE = "dataset"
try:
    files = list_repo_files("rhasspy/piper-checkpoints", repo_type="dataset")
except Exception as e:  # noqa: BLE001
    log("як набір даних не вийшло:", e)
    REPO_TYPE = "model"
    files = list_repo_files("rhasspy/piper-checkpoints")
ckpt = None
for pref in ["en/en_US/lessac/medium", "en/en_US/"]:
    c = [f for f in files if f.startswith(pref) and f.endswith(".ckpt") and "medium" in f]
    if c:
        ckpt = hf_hub_download("rhasspy/piper-checkpoints", sorted(c)[-1], repo_type=REPO_TYPE)
        break
log("початкова точка:", ckpt)
if ckpt is None:
    fail("не знайдено початкової точки")

# ---- 6. Навчання (час — скільки лишилось до межі Kaggle, але не більше HOURS)
left_h = 11.4 - (time.time() - T0) / 3600.0
train_h = max(1.0, min(HOURS, left_h))
hh = int(train_h)
mm = int((train_h - hh) * 60)
log("навчання годин: %.2f" % train_h)
root = os.path.join(TMP, "run")
cfg = os.path.join(OUT, "nika-multi.onnx.json")
cmd = ("python -m {mod}.train fit --data.voice_name nika_multi --data.csv_path {csv} --data.audio_dir {wavs} "
       "--model.sample_rate 22050 --data.espeak_voice en-us --data.phoneme_type text --data.cache_dir {cache} "
       "--data.config_path {cfg} --data.batch_size 24 --model.warmstart_ckpt {ckpt} "
       "--trainer.max_epochs {ep} --trainer.max_time 00:{hh:02d}:{mm:02d}:00 --trainer.accelerator gpu "
       "--trainer.devices 1 --trainer.default_root_dir {root} --trainer.check_val_every_n_epoch 25 "
       "--trainer.enable_progress_bar false").format(
    mod=MOD, csv=csv, wavs=ALL, cache=os.path.join(TMP, "cache"), cfg=cfg, ckpt=ckpt, ep=EPOCHS, hh=hh, mm=mm,
    root=root)
status("навчання: один голос на три мови")
sh(cmd, check=False)

# ---- 7. Остання точка, модель ONNX, зразки
cks = sorted(glob.glob(root + "/**/last.ckpt", recursive=True), key=os.path.getmtime)
if not cks:
    cks = sorted(glob.glob(root + "/**/*.ckpt", recursive=True), key=os.path.getmtime)
if not cks:
    fail("навчання не дало жодної точки (див. train-log.txt)")
last = cks[-1]
log("точка:", last)
shutil.copy(last, os.path.join(OUT, "nika-multi.ckpt"))
onnx = os.path.join(OUT, "nika-multi.onnx")
sh("python -m {mod}.train.export_onnx --checkpoint {c} --output-file {o}".format(mod=MOD, c=last, o=onnx))
if not os.path.exists(cfg):
    for c in glob.glob(TMP + "/**/config.json", recursive=True):
        shutil.copy(c, cfg)
# Позначка для Ніка TTS: мова кожного шматка задає свою вимову (uk — IPA словника, ru і en — espeak).
try:
    cj = json.load(open(cfg, encoding="utf-8"))
    cj["nika"] = {"multi": True, "languages": LANGS, "uk": "ipa", "ru": "espeak:ru", "en": "espeak:en-us"}
    json.dump(cj, open(cfg, "w", encoding="utf-8"), ensure_ascii=False, indent=2)
except Exception as e:  # noqa: BLE001
    log("позначка в конфігурації не записалась:", e)

SAMPLES = {
    "uk": ["Привіт! Це новий голос Ніки.", "Нове повідомлення від Олени: зателефонуй мені, будь ласка."],
    "ru": ["Привет! Это новый голос Ники.", "Новое сообщение от Елены: перезвони мне, пожалуйста."],
    "en": ["Hello! This is the new voice of Nika.", "New message from Helen: call me back, please."],
}
try:
    import re as _re
    import wave

    pv_mod = first_module([MOD, "piper", "piper_tts"])
    pv = pv_mod.PiperVoice.load(onnx, config_path=cfg)
    uk_front = None
    try:
        sh("pip install -q git+https://github.com/patriotyk/ukrainian-word-stress git+https://github.com/patriotyk/ipa-uk")
        from ipa_uk import ipa as _ipa
        from ukrainian_word_stress import Stressifier, StressSymbol

        _st = Stressifier(stress_symbol=StressSymbol.CombiningAcuteAccent)

        def uk_front(t):
            t = unicodedata.normalize("NFKC", t.strip().replace('"', ""))
            t = _re.sub(r"[‐-―−]", "-", t).replace(" - ", ": ")
            return unicodedata.normalize("NFD", _ipa(_st(t))).replace("͡", "").replace("͜", "")
    except Exception as e:  # noqa: BLE001
        log("наголоси для українських зразків не вийшли:", e)
    for lang in LANGS:
        for i, t in enumerate(SAMPLES[lang]):
            if lang == "uk":
                ph = uk_front(t) if uk_front else [r.split("|", 1)[1] for r in ROWS["uk"]][i]
            else:
                ph = espeak_phonemes(lang, t)
            ph = keep_known(ph, {})
            with wave.open(os.path.join(OUT, "zrazok-multi-%s-%d.wav" % (lang, i + 1)), "wb") as wf:
                pv.synthesize_wav(ph, wf)
    log("зразки готові")
except Exception as e:  # noqa: BLE001
    log("зразки не вийшли:", e)
json.dump({"voice": VOICE, "seconds": int(time.time() - T0), "checkpoint": os.path.basename(last)},
          open(os.path.join(OUT, "done.json"), "w"))
status("ГОТОВО: один голос на три мови")
