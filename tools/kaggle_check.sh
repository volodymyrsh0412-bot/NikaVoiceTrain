#!/bin/bash
# Only looks at the training on Kaggle, changes nothing. Result: perevirka/PEREVIRKA.txt
pip install -q -U kaggle six >/dev/null 2>&1
mkdir -p ~/.kaggle && printf '%s' "$KAGGLE_API_TOKEN" > ~/.kaggle/access_token && chmod 600 ~/.kaggle/access_token
mkdir -p perevirka
python3 - <<'PY' > perevirka/PEREVIRKA.txt 2>&1
import os, datetime, traceback
user = os.environ.get("KAGGLE_USERNAME", "")
ref = user + "/nika-voice-train"
print("ПЕРЕВІРКА НАВЧАННЯ ГОЛОСІВ")
print("Час перевірки (UTC):", datetime.datetime.utcnow().strftime("%Y-%m-%d %H:%M"))
print("Kaggle:", user, " навчання:", ref)
print()
try:
    from kaggle.api.kaggle_api_extended import KaggleApi
    api = KaggleApi(); api.authenticate()
except Exception as e:
    print("НЕ ВДАЛОСЯ УВІЙТИ В KAGGLE:", e); raise SystemExit
def g(o, *names):
    for n in names:
        v = getattr(o, n, None)
        if v not in (None, ""): return v
        if isinstance(o, dict) and o.get(n) not in (None, ""): return o.get(n)
    return None
status = ""
try:
    st = api.kernels_status(ref)
    status = str(g(st, "status") or st).lower()
    fail = g(st, "failure_message", "failureMessage")
    print("СТАН (як каже Kaggle):", g(st, "status") or st)
    if fail: print("Повідомлення про помилку:", fail)
except Exception as e:
    print("Стан не отримано:", e)
print()
if "running" in status:
    print("ПОЯСНЕННЯ: навчання зараз іде. Одне навчання триває не більше 12 годин.")
elif "queued" in status:
    print("ПОЯСНЕННЯ: навчання в черзі, чекає вільну відеокарту. Якщо в черзі довше кількох годин —")
    print("найімовірніше, закінчилися безкоштовні години відеокарти на цей тиждень (видно в профілі Kaggle).")
elif "complete" in status:
    print("ПОЯСНЕННЯ: навчання ЗАКІНЧИЛОСЯ. Запустіть zabraty.bat, щоб забрати голос.")
elif "error" in status:
    print("ПОЯСНЕННЯ: навчання ВПАЛО. Нижче журнал, надішліть цей файл Claude.")
elif "cancel" in status:
    print("ПОЯСНЕННЯ: навчання ЗУПИНЕНО (вручну або новим запуском поверх старого).")
else:
    print("ПОЯСНЕННЯ: незвичний стан, надішліть цей файл Claude.")
print()
try:
    ks = api.kernels_list(mine=True, page_size=20)
    print("МОЇ ПРОГРАМИ НА KAGGLE:")
    for k in ks:
        lr = g(k, "last_run_time", "lastRunTime")
        line = "  %s | останній запуск: %s" % (g(k, "ref") or g(k, "title"), lr)
        try:
            t = lr if isinstance(lr, datetime.datetime) else datetime.datetime.fromisoformat(str(lr).replace("Z", "+00:00"))
            if t.tzinfo: t = t.replace(tzinfo=None)
            line += " (%.1f год тому)" % ((datetime.datetime.utcnow() - t).total_seconds() / 3600)
        except Exception:
            pass
        print(line)
except Exception as e:
    print("Список програм не отримано:", e)
print()
try:
    fs = api.dataset_list_files(user + "/nika-voice-data")
    files = getattr(fs, "files", None) or getattr(fs, "dataset_files", None) or []
    print("ЗАПИСИ ГОЛОСУ НА KAGGLE (набір nika-voice-data): файлів", len(files))
    for f in list(files)[:15]:
        print("  ", g(f, "name") or f, g(f, "total_bytes", "totalBytes", "size") or "")
except Exception as e:
    print("Набір записів не знайдено або помилка:", e)
print()
if "complete" in status or "error" in status or "cancel" in status:
    try:
        os.makedirs("perevirka/out", exist_ok=True)
        api.kernels_output(ref, path="perevirka/out")
        print("ЖУРНАЛ НАВЧАННЯ (останні рядки):")
        for root, _, names in os.walk("perevirka/out"):
            for n in names:
                if n.endswith(".log") or n == "train-log.txt":
                    lines = open(os.path.join(root, n), encoding="utf-8", errors="replace").read().splitlines()
                    print("--", n)
                    for l in lines[-60:]: print(l)
        for root, _, names in os.walk("perevirka/out"):
            for n in names:
                if n.endswith((".ckpt", ".onnx", ".wav")): os.remove(os.path.join(root, n))
    except Exception as e:
        print("Журнал не отримано:", e)
PY
cat perevirka/PEREVIRKA.txt
