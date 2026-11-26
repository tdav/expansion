# Озвучка обучающего видео (Silero TTS)

Локальный синтез русской речи на CPU, интернет нужен только для установки.

## Установка

Нужны Python 3.13 и ffmpeg (по умолчанию `D:/Install/FFMpeg/ffmpeg`, другой путь — переменная `FFMPEG`).
Команды — из корня репозитория:

```powershell
python -m venv tools/video/.venv
tools/video/.venv/Scripts/python.exe -m pip install torch==2.15.0 --index-url https://download.pytorch.org/whl/cpu
tools/video/.venv/Scripts/python.exe -m pip install omegaconf==2.4.0
New-Item -ItemType Directory -Force tools/video/models
curl.exe -fL https://models.silero.ai/models/tts/ru/v5_6_ru.pt -o tools/video/models/v5_6_ru.pt
```

SHA-256 модели: `04CC9B1D08CE38BCAA9D02C488D80D3E6806D17F7EAA7C95982F36A3CBF50B2E`.

## Озвучить текст

```powershell
tools/video/.venv/Scripts/python.exe -I tools/video/tts.py --text-file tools/video/samples/probe.txt --out build/video/probe_xenia.wav --speaker xenia
```

- Голоса: `xenia`, `kseniya`, `baya`, `aidar`, `eugene`. Частота `--rate`: 48000 (по умолчанию), 24000, 8000.
- Результат — WAV моно 16 бит, громкость около −16 LUFS.
- Цифры, латиницу и `%` модель не произносит: пишите словами («двадцать», «Эксп+эншн»). Скрипт откажется озвучивать такой текст.
- Ударение вручную — `+` перед гласной: `з+амок`.
- Пустая строка между абзацами даёт паузу подлиннее.

## Лицензия

Модель `v5_6_ru` из [snakers4/silero-models](https://github.com/snakers4/silero-models) распространяется под
**CC BY-NC 4.0**: только некоммерческое использование, с указанием авторства.

Решение пользователя от 2026-11-26: для обучающего видео это исключение из правила «только CC0/CC-BY/своё»
принято, голос — `xenia`. На игру и её ассеты исключение не распространяется. В самом видео нужно указать
авторство: Silero Models, CC BY-NC 4.0.
