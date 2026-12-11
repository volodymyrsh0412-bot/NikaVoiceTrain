#!/bin/bash
# Finds a voice that was trained earlier: 1) the copies of the earlier runs on GitHub (golosy, tochky),
# 2) the output on Kaggle, 3) if only the checkpoint is left - makes the onnx from it. Result: vryatovano/<voice>.
V="${1:-uk}"
R="$GITHUB_REPOSITORY"
OUT="vryatovano/$V"
REP="vryatovano/ZVIT.txt"
mkdir -p "$OUT" tmp
log() { echo "$*" | tee -a "$REP"; }
log "ПОШУК ГОЛОСУ: $V"
log "Час (UTC): $(date -u '+%Y-%m-%d %H:%M')"
log ""
ONNX=""; JSON=""; CKPT=""

take() {   # $1 - folder to look in, $2 - where it was found
  local f j c
  f=$(find "$1" -name "nika-$V.onnx" 2>/dev/null | head -1)
  j=$(find "$1" -name "nika-$V.onnx.json" 2>/dev/null | head -1)
  c=$(find "$1" -name "nika-$V.ckpt" 2>/dev/null | head -1)
  if [ -n "$f" ] && [ -z "$ONNX" ]; then
    ONNX="$f"; log "ЗНАЙДЕНО модель nika-$V.onnx: $2"
    cp "$f" "$OUT/"
    for s in "$(dirname "$f")"/zrazok-"$V"-*.wav "$(dirname "$f")"/train-log.txt; do [ -f "$s" ] && cp "$s" "$OUT/"; done
  fi
  if [ -n "$j" ] && [ -z "$JSON" ]; then JSON="$j"; cp "$j" "$OUT/"; log "знайдено nika-$V.onnx.json: $2"; fi
  if [ -n "$c" ] && [ -z "$CKPT" ]; then CKPT="$c"; log "знайдено точку навчання nika-$V.ckpt: $2"; fi
}

# 1. GitHub: every earlier run of "Fetch voice", newest first.
log "1. GitHub, попередні запуски zabraty.bat:"
IDS=$(gh run list -R "$R" --workflow fetch.yml --limit 200 --json databaseId --jq '.[].databaseId' 2>>"$REP")
N=0
for id in $IDS; do
  N=$((N+1))
  NAMES=$(gh api "repos/$R/actions/runs/$id/artifacts" --jq '.artifacts[] | select(.expired==false) | .name' 2>/dev/null)
  [ -z "$NAMES" ] && continue
  for a in $NAMES; do
    case "$a" in golosy|tochky) ;; *) continue;; esac
    d="tmp/gh-$id-$a"
    gh run download "$id" -R "$R" -n "$a" -D "$d" >/dev/null 2>&1 || continue
    take "$d" "GitHub, запуск $id ($a)"
  done
  if [ -n "$ONNX" ] && [ -n "$JSON" ]; then break; fi
done
log "   переглянуто запусків: $N"
[ -z "$ONNX" ] && log "   моделі nika-$V.onnx на GitHub немає (копії могли бути стерті очищенням або минув строк)."
log ""

# 2. Kaggle: what the last run of the training left.
if [ -z "$ONNX" ]; then
  log "2. Kaggle:"
  pip install -q -U kaggle six >/dev/null 2>&1
  mkdir -p ~/.kaggle && printf '%s' "$KAGGLE_API_TOKEN" > ~/.kaggle/access_token && chmod 600 ~/.kaggle/access_token
  kaggle kernels status "$KAGGLE_USERNAME/nika-voice-train" 2>&1 | tee -a "$REP"
  if kaggle kernels output "$KAGGLE_USERNAME/nika-voice-train" -p tmp/kaggle >>"$REP" 2>&1; then
    take tmp/kaggle "Kaggle, остання версія"
  fi
  [ -z "$ONNX" ] && log "   в останній версії на Kaggle голосу $V немає. Старші версії видно тільки на сайті: kaggle.com/code/$KAGGLE_USERNAME/nika-voice-train → Version → потрібна версія → Output."
  log ""
fi

# 3. Only the checkpoint: make the onnx from it here.
if [ -z "$ONNX" ] && [ -n "$CKPT" ]; then
  log "3. Роблю модель з точки навчання (це 10-20 хвилин)..."
  pip install -q torch --index-url https://download.pytorch.org/whl/cpu >>"$REP" 2>&1
  git clone -q --depth 1 https://github.com/OHF-Voice/piper1-gpl.git /tmp/p1 >>"$REP" 2>&1
  (cd /tmp/p1 && pip install -q -e '.[train]') >>"$REP" 2>&1
  MOD=piper_tts
  python -c 'import piper_tts.train' 2>/dev/null || MOD=piper
  if python -m $MOD.train.export_onnx --checkpoint "$CKPT" --output-file "$OUT/nika-$V.onnx" >>"$REP" 2>&1; then
    ONNX="$OUT/nika-$V.onnx"
    log "   модель зроблено з точки навчання."
    if [ -z "$JSON" ]; then
      python3 - "$V" "$OUT/nika-$V.onnx.json" <<'PY' >>"$REP" 2>&1 && JSON=1 && log "   файл налаштувань голосу зроблено заново."
import json, sys
from piper_tts.phoneme_ids import DEFAULT_PHONEME_ID_MAP as M
v, path = sys.argv[1], sys.argv[2]
cfg = {"audio": {"sample_rate": 22050}, "espeak": {"voice": {"uk": "uk", "ru": "ru", "en": "en-us"}[v]},
       "phoneme_type": "text" if v == "uk" else "espeak", "num_symbols": 256, "num_speakers": 1,
       "inference": {"noise_scale": 0.667, "length_scale": 1.0, "noise_w": 0.8}, "phoneme_id_map": M,
       "speaker_id_map": {}, "hop_length": 256, "default_speaker_id": 0, "piper_version": "1.5.0"}
json.dump(cfg, open(path, "w", encoding="utf-8"), ensure_ascii=False, indent=2)
PY
    fi
  else
    log "   не вийшло зробити модель з точки навчання."
  fi
  log ""
fi

if [ -n "$ONNX" ]; then
  log "ПІДСУМОК: голос $V ЗНАЙДЕНО. Файли в папці golosy\\$V."
else
  log "ПІДСУМОК: голосу $V не знайдено ні на GitHub, ні на Kaggle. Його треба навчити ще раз (записи на Kaggle є, це до 10 годин) — напишіть Claude."
fi
ls -la "$OUT" >>"$REP" 2>&1
