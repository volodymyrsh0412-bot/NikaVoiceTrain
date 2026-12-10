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
if kaggle datasets status "$DS" >/dev/null 2>&1; then
  kaggle datasets version -p up -m "new records" -r skip
else
  kaggle datasets create -p up -r skip
fi
for i in $(seq 1 60); do
  s=$(kaggle datasets status "$DS" 2>&1 || true)
  echo "стан набору: $s"
  case "$s" in *ready*) exit 0;; esac
  sleep 20
done
echo "набір так і не став готовим"; exit 1
