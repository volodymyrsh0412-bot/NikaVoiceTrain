#!/bin/bash
# Records -> one private Kaggle dataset "nika-voice-data" (uk.tar.gz, ru.tar.gz, en.tar.gz).
set -e
pip install -q -U kaggle six
if [ -z "$KAGGLE_API_TOKEN" ] || [ -z "$KAGGLE_USERNAME" ]; then echo "НЕМАЄ КЛЮЧА АБО ІМЕНІ KAGGLE"; exit 1; fi
mkdir -p ~/.kaggle && printf '%s' "$KAGGLE_API_TOKEN" > ~/.kaggle/access_token && chmod 600 ~/.kaggle/access_token
DS="$KAGGLE_USERNAME/nika-voice-data"
cat > up/dataset-metadata.json <<J
{"title": "nika-voice-data", "id": "$DS", "licenses": [{"name": "CC-BY-SA-4.0"}]}
J
echo "ім'я Kaggle: $KAGGLE_USERNAME"
# Version 5: from upload.yml the records already on Kaggle are used again (no new upload).
if [ "$REUSE_DATASET" = "1" ]; then
  s=$(kaggle datasets status "$DS" 2>&1 || true)
  echo "стан набору: $s"
  case "$s" in *ready*) echo "Набір записів уже є на Kaggle, використовую його."; exit 0;; esac
fi
if kaggle datasets status "$DS" >/dev/null 2>&1; then
  out=$(kaggle datasets version -p up -m "new records" -r skip 2>&1) || true
else
  out=$(kaggle datasets create -p up -r skip 2>&1) || true
fi
echo "$out"
# Version 3: a wrong Kaggle name does not wait 20 minutes, it says so at once.
case "$out" in
  *"Invalid Owner"*|*"403"*|*Forbidden*) echo "НЕПРАВИЛЬНЕ ІМ'Я KAGGLE: \"$KAGGLE_USERNAME\". Запустіть prodovzhyty.bat і введіть ім'я з адреси профілю kaggle.com/ІМ'Я."; exit 1;;
  *rror*) echo "НАБІР НЕ СТВОРЕНО"; exit 1;;
esac
for i in $(seq 1 60); do
  s=$(kaggle datasets status "$DS" 2>&1 || true)
  echo "стан набору: $s"
  # Version 5: just after creation Kaggle answers 403 for a few minutes — that is "not ready yet".
  case "$s" in *ready*) exit 0;; esac
  sleep 20
done
echo "набір так і не став готовим"; exit 1
