#!/bin/bash
# Starts the training of one voice on Kaggle (a script on a T4 GPU, up to 12 hours). Usage: kaggle_push.sh uk|ru|en
set -e
V="$1"
pip install -q -U kaggle six
mkdir -p ~/.kaggle && printf '%s' "$KAGGLE_API_TOKEN" > ~/.kaggle/access_token && chmod 600 ~/.kaggle/access_token
mkdir -p kern
sed -e "s/__VOICE__/$V/" -e "s/__HOURS__/9.5/" -e "s/__EPOCHS__/600/" kaggle/train.py > kern/train.py
meta() {
cat > kern/kernel-metadata.json <<J
{"id": "$KAGGLE_USERNAME/nika-voice-train", "title": "nika-voice-train", "code_file": "train.py",
 "language": "python", "kernel_type": "script", "is_private": true, "enable_gpu": true, "enable_internet": true,
 "machine_shape": "$1", "dataset_sources": ["$KAGGLE_USERNAME/nika-voice-data"], "competition_sources": [],
 "kernel_sources": [], "model_sources": []}
J
}
meta NvidiaTeslaT4
if ! kaggle kernels push -p kern; then
  echo "з T4 не вийшло, пробую без вибору відеокарти"
  meta ""
  kaggle kernels push -p kern
fi
echo "$V" > started-voice.txt
echo "НАВЧАННЯ ЗАПУЩЕНО: $V"
