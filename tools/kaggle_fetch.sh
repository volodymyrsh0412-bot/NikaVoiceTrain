#!/bin/bash
# Checks the training on Kaggle. Finished: takes the voice (onnx, json, samples, log) and starts the next voice.
set -e
NEXT="$1"
pip install -q -U kaggle six
mkdir -p ~/.kaggle && printf '%s' "$KAGGLE_API_TOKEN" > ~/.kaggle/access_token && chmod 600 ~/.kaggle/access_token
K="$KAGGLE_USERNAME/nika-voice-train"
mkdir -p golosy
S=$(kaggle kernels status "$K" 2>&1 || true)
echo "стан: $S"
echo "$S" > golosy/STAN.txt
# Version 2: the Kaggle tool itself broke (not "still training") -> a clear error.
case "$S" in *Traceback*|*"No module named"*) echo "ПОМИЛКА ПРОГРАМИ KAGGLE, надішліть цей файл Claude." >> golosy/STAN.txt; exit 1;; esac
case "$S" in
  *complete*|*COMPLETE*|*error*|*ERROR*|*cancel*|*CANCEL*) ;;
  *) echo "Ще вчиться. Запустіть zabraty.bat пізніше." >> golosy/STAN.txt; exit 0;;
esac
kaggle kernels output "$K" -p golosy/out || true
mkdir -p tochky && find golosy/out -name '*.ckpt' -exec mv {} tochky/ \; || true
V=$(python3 -c "import json;print(json.load(open('golosy/out/out/done.json'))['voice'])" 2>/dev/null || \
    python3 -c "import json;print(json.load(open('golosy/out/done.json'))['voice'])" 2>/dev/null || echo "")
echo "готовий голос: ${V:-немає}" | tee -a golosy/STAN.txt
case "$S" in *error*|*ERROR*|*cancel*|*CANCEL*) echo "НАВЧАННЯ ВПАЛО, журнал у папці out" >> golosy/STAN.txt; exit 0;; esac
if [ "$NEXT" = "auto" ]; then
  case "$V" in uk) NEXT=ru;; ru) NEXT=en;; *) NEXT=none;; esac
fi
if [ "$NEXT" != "none" ] && [ -n "$NEXT" ]; then
  bash tools/kaggle_push.sh "$NEXT"
  echo "Запущено навчання наступного голосу: $NEXT" >> golosy/STAN.txt
fi
