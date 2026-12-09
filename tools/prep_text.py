# -*- coding: utf-8 -*-
"""Речення для начитки: Tatoeba (CC BY 2.0) + короткі фрази як у меню телефона. Без цифр (вчитель читає цифри погано;
на телефоні числа перетворює на слова сам «Голос Ніки»). Запуск: python prep_text.py <тека> <скільки>"""
import bz2
import os
import random
import re
import sys
import urllib.request

OUT = sys.argv[1]
N = int(sys.argv[2])
os.makedirs(OUT, exist_ok=True)
LANG = {"uk": "ukr", "ru": "rus", "en": "eng"}
UK_ABC = "абвгґдеєжзиіїйклмнопрстуфхцчшщьюя'’ʼ"
RU_ABC = "абвгдеёжзийклмнопрстуфхцчшщъыьэюя"
EN_ABC = "abcdefghijklmnopqrstuvwxyz'"

UI = {
    "uk": "Налаштування. Кнопка. Двічі торкніться, щоб активувати. Головний екран. Сповіщення. Нове повідомлення. "
          "Вхідний дзвінок. Пропущений виклик. Заряд батареї низький. Підключено до мережі. Немає підключення до інтернету. "
          "Вимкнено. Увімкнено. Позначено. Не позначено. Поле редагування. Пошук. Назад. Далі. Готово. Скасувати. "
          "Відкрити меню. Закрити. Видалити. Надіслати. Відповісти. Переслати. Копіювати. Вставити. Виділити все. "
          "Гучність. Яскравість. Блютуз. Режим польоту. Ліхтарик. Камера. Галерея. Контакти. Телефон. Повідомлення. "
          "Календар. Годинник. Будильник. Погода. Карти. Музика. Відео. Файли. Завантаження. Оновлення програми. "
          "Перезавантажити телефон. Екран заблоковано. Введіть пін-код. Неправильний пароль, спробуйте ще раз. "
          "Список, сорок елементів. Вкладка, вибрано. Посилання. Зображення. Заголовок. Прокрутіть униз. "
          "Сторінка два з трьох. Немає нових сповіщень. Друкуйте повідомлення. Голосове повідомлення. Запис звуку.",
    "ru": "Настройки. Кнопка. Дважды коснитесь, чтобы активировать. Главный экран. Уведомления. Новое сообщение. "
          "Входящий звонок. Пропущенный вызов. Низкий заряд батареи. Подключено к сети. Нет подключения к интернету. "
          "Выключено. Включено. Отмечено. Не отмечено. Поле редактирования. Поиск. Назад. Далее. Готово. Отмена. "
          "Открыть меню. Закрыть. Удалить. Отправить. Ответить. Переслать. Копировать. Вставить. Выделить всё. "
          "Громкость. Яркость. Блютуз. Режим полёта. Фонарик. Камера. Галерея. Контакты. Телефон. Сообщения. "
          "Календарь. Часы. Будильник. Погода. Карты. Музыка. Видео. Файлы. Загрузки. Обновление приложения. "
          "Перезагрузить телефон. Экран заблокирован. Введите пин-код. Неверный пароль, попробуйте ещё раз. "
          "Список, сорок элементов. Вкладка, выбрано. Ссылка. Изображение. Заголовок. Прокрутите вниз.",
    "en": "Settings. Button. Double tap to activate. Home screen. Notifications. New message. Incoming call. "
          "Missed call. Battery low. Connected to the network. No internet connection. Off. On. Checked. Not checked. "
          "Edit box. Search. Back. Next. Done. Cancel. Open menu. Close. Delete. Send. Reply. Forward. Copy. Paste. "
          "Select all. Volume. Brightness. Bluetooth. Airplane mode. Flashlight. Camera. Gallery. Contacts. Phone. "
          "Messages. Calendar. Clock. Alarm. Weather. Maps. Music. Video. Files. Downloads. App update. "
          "Restart the phone. Screen locked. Enter your PIN. Wrong password, try again. List, forty items. "
          "Tab, selected. Link. Image. Heading. Scroll down.",
}


def ok(lang, s):
    if not (12 <= len(s) <= 170) or re.search(r"[0-9\"«»()\[\]{}<>/\\@#$%^&*_=+~|]", s):
        return False
    if s[-1] not in ".!?…":
        return False
    abc = {"uk": UK_ABC, "ru": RU_ABC, "en": EN_ABC}[lang]
    letters = [c for c in s.lower() if c.isalpha() or c in "'’ʼ"]
    if not letters or any(c not in abc for c in letters):
        return False
    if lang == "uk" and re.search("[ыэъё]", s.lower()):
        return False
    if lang == "ru" and re.search("[іїєґ]", s.lower()):
        return False
    return True


for lang, code in LANG.items():
    url = "https://downloads.tatoeba.org/exports/per_language/%s/%s_sentences.tsv.bz2" % (code, code)
    print("завантажую", url, flush=True)
    data = urllib.request.urlopen(url, timeout=300).read()
    seen = set()
    sents = []
    for line in bz2.decompress(data).decode("utf-8", "ignore").splitlines():
        p = line.split("\t")
        if len(p) < 3:
            continue
        s = re.sub(r"\s+", " ", p[2]).strip().replace("’", "'").replace("ʼ", "'")
        k = s.lower()
        if k in seen or not ok(lang, s):
            continue
        seen.add(k)
        sents.append(s)
    print(lang, "придатних речень:", len(sents), flush=True)
    random.Random(1234).shuffle(sents)
    # Some longer sentences first: they carry more sound per sentence.
    longer = [s for s in sents if len(s) >= 45]
    short = [s for s in sents if len(s) < 45]
    ui = [u.strip() + "." for u in UI[lang].split(".") if u.strip()]
    pick = ui + longer[: int(N * 0.7)] + short[: N]
    pick = pick[:N]
    with open(os.path.join(OUT, lang + ".txt"), "w", encoding="utf-8") as f:
        f.write("\n".join(pick) + "\n")
    print(lang, "вибрано:", len(pick), flush=True)
