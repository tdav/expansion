"""Детерминированный генератор SFX игры Expansion (только стандартная библиотека + ffmpeg для замера).

Запуск из корня проекта:
    python tools/sfx_gen/gen.py                    # пересоздать assets/sfx/*.wav
    python tools/sfx_gen/gen.py --music <папка>    # ещё и собрать assets/music/*.ogg из оригиналов
ffmpeg берётся из переменной FFMPEG, иначе D:/Install/FFMpeg/ffmpeg.
"""
import array
import math
import os
import random
import re
import subprocess
import sys
import wave
from pathlib import Path

RATE = 44100
SFX_LUFS = -14.0
MUSIC_LUFS = -18.0
CEILING = 10 ** (-1.0 / 20)  # потолок пиков: -1 dBFS
FFMPEG = os.environ.get("FFMPEG", "D:/Install/FFMpeg/ffmpeg")
ROOT = Path(__file__).resolve().parents[2]

# Тембры: (кратность частоты, амплитуда)
SINE = [(1, 1.0)]
BELL = [(1, 1.0), (2, 0.35), (3.01, 0.12)]
PAD = [(1, 1.0), (1.004, 0.6), (2, 0.3), (3, 0.12)]  # 1.004 — лёгкая расстройка, «хорус»
BRASS = [(1, 1.0), (1.003, 0.5), (2, 0.5), (3, 0.3), (4, 0.18), (5, 0.1)]
BUZZ = [(1, 1.0), (3, 0.33), (5, 0.15)]

# Ноты, Гц
A2, A3, C4, D4, E4, F4, G4, A4, C5, E5, G5, C6 = (
    110.0, 220.0, 261.63, 293.66, 329.63, 349.23, 392.0, 440.0, 523.25, 659.25, 783.99, 1046.5)


def tone(buf, start, length, freq, amp, partials=SINE, attack=0.005, decay=3.0, release=0.03, end_freq=None):
    """Добавляет в буфер ноту: линейная атака, экспоненциальный спад, мягкий хвост.

    decay — скорость спада (больше — короче звук); end_freq — глиссандо к этой частоте.
    """
    first = int(start * RATE)
    count = min(int(length * RATE), len(buf) - first)
    phase = 0.0
    for i in range(count):
        t = i / RATE
        f = freq if end_freq is None else freq * (end_freq / freq) ** (i / count)
        phase += 2 * math.pi * f / RATE
        env = min(1.0, t / attack) * math.exp(-decay * t) * min(1.0, (count - i) / (release * RATE))
        buf[first + i] += amp * env * sum(a * math.sin(phase * k) for k, a in partials)


def whoosh(buf, seed, low_hz, high_hz, amp):
    """Белый шум через полосовой фильтр (state variable), центр плавно едет вверх и чуть назад."""
    rng = random.Random(seed)
    lp = bp = 0.0
    n = len(buf)
    for i in range(n):
        x = i / n
        center = low_hz * (high_hz / low_hz) ** math.sin(x * math.pi * 0.65)
        f = 2 * math.sin(math.pi * center / RATE)
        lp += f * bp
        hp = rng.uniform(-1, 1) - lp - 0.45 * bp  # 0.45 — добротность: меньше — свистит сильнее
        bp += f * hp
        buf[i] += amp * bp * math.sin(math.pi * x ** 0.6) ** 2


def blank(seconds):
    return [0.0] * int(seconds * RATE)


def select():
    b = blank(0.16)
    tone(b, 0.0, 0.16, A4 * 2, 0.6, BELL, decay=22)
    tone(b, 0.025, 0.135, E5 * 2, 0.35, SINE, decay=26)
    return b


def click():
    b = blank(0.1)
    tone(b, 0.0, 0.1, 1200.0, 0.7, BELL, attack=0.002, decay=30, release=0.02, end_freq=800.0)
    return b


def deny():
    b = blank(0.3)
    for start, freq in ((0.0, 196.0), (0.13, 174.61)):
        tone(b, start, 0.14, freq, 0.5, BUZZ, attack=0.008, decay=6, release=0.04)
    return b


def send():
    b = blank(0.55)
    whoosh(b, 7, 250.0, 2600.0, 0.5)
    tone(b, 0.0, 0.45, C4, 0.12, SINE, attack=0.1, decay=4, release=0.2, end_freq=C5)
    return b


def capture():
    b = blank(1.1)
    for i, freq in enumerate((C5, E5, G5, C6)):
        tone(b, i * 0.045, 1.1 - i * 0.045, freq, 0.3, BELL, attack=0.01, decay=3.5, release=0.25)
    tone(b, 0.0, 1.1, C4, 0.3, PAD, attack=0.03, decay=3, release=0.3)
    return b


def lose():
    b = blank(0.8)
    tone(b, 0.0, 0.8, A3, 0.6, PAD, attack=0.02, decay=2.5, release=0.25, end_freq=A2)
    tone(b, 0.0, 0.8, A2, 0.3, SINE, attack=0.05, decay=2, release=0.25, end_freq=A2 * 0.75)
    return b


def victory():
    b = blank(1.5)
    for start, freq in ((0.0, G4), (0.14, C5), (0.28, E5)):
        tone(b, start, 0.16, freq, 0.35, BRASS, attack=0.02, decay=3, release=0.05)
    for freq, amp in ((C4, 0.25), (E5, 0.2), (G5, 0.25), (C6, 0.12), (C5, 0.25)):
        tone(b, 0.44, 1.06, freq, amp, BRASS, attack=0.03, decay=1.6, release=0.5)
    return b


def defeat():
    b = blank(1.5)
    for start, freq in ((0.0, E4), (0.22, D4), (0.44, C4)):
        tone(b, start, 0.3, freq, 0.35, PAD, attack=0.03, decay=3, release=0.1)
    for freq, amp in ((A2, 0.4), (A3, 0.3), (C4, 0.22), (E4, 0.15)):
        tone(b, 0.66, 0.84, freq, amp, PAD, attack=0.06, decay=1.8, release=0.45)
    return b


SFX = [select, send, capture, lose, deny, victory, defeat, click]
# имя трека -> путь к скачанному оригиналу внутри папки --music (ссылки — в assets/CREDITS.md)
MUSIC = {
    "menu": "Exploration Theme.wav",
    "battle": "claimed_by_the_void_loop.flac",
    "finale": "space_battle_bpm130.ogg",
}


def pcm(samples):
    return array.array("h", (int(s * 32767) for s in samples)).tobytes()


def measure(args, data=None):
    """Интегральная громкость (LUFS) по ffmpeg ebur128."""
    log = subprocess.run(
        [FFMPEG, "-hide_banner", "-nostats", *args, "-af", "ebur128", "-f", "null", "-"],
        input=data, capture_output=True, check=True).stderr.decode("utf-8", "replace")
    return float(re.findall(r"I:\s+(-?[\d.]+) LUFS", log)[-1])


def loudness(samples):
    # ebur128 считает блоками по 400 мс, поэтому короткий звук повторяем до 3 с
    repeats = math.ceil(3 * RATE / len(samples))
    return measure(["-f", "s16le", "-ar", str(RATE), "-ac", "1", "-i", "-"], pcm(samples) * repeats)


def normalize(raw):
    """Подбирает усиление под SFX_LUFS; пики мягко (tanh) ограничиваются потолком."""
    gain = CEILING / max(map(abs, raw))
    for _ in range(8):
        out = [CEILING * math.tanh(s * gain / CEILING) for s in raw]
        error = SFX_LUFS - loudness(out)
        if abs(error) < 0.2:
            break
        gain *= 10 ** (error / 20)
    return out


def main():
    sfx_dir = ROOT / "assets" / "sfx"
    sfx_dir.mkdir(parents=True, exist_ok=True)
    for make in SFX:
        out = normalize(make())
        path = sfx_dir / f"{make.__name__}.wav"
        with wave.open(str(path), "wb") as w:
            w.setnchannels(1)
            w.setsampwidth(2)
            w.setframerate(RATE)
            w.writeframes(pcm(out))
        seconds, lufs = len(out) / RATE, loudness(out)
        peak = 20 * math.log10(max(map(abs, out)))
        print(f"{path.name:12} {seconds:5.2f} с  {lufs:6.1f} LUFS  пик {peak:5.1f} dBFS")
        assert 0.1 <= seconds <= 1.5, f"{path.name}: длительность вне 0.1–1.5 с"
        assert abs(lufs - SFX_LUFS) <= 1.0, f"{path.name}: громкость вне допуска"
        assert peak <= -0.9, f"{path.name}: пик выше потолка"

    if "--music" not in sys.argv:
        return
    source_dir = Path(sys.argv[sys.argv.index("--music") + 1])
    music_dir = ROOT / "assets" / "music"
    music_dir.mkdir(parents=True, exist_ok=True)
    for name, source in MUSIC.items():
        src = next(source_dir.rglob(source))
        path = music_dir / f"{name}.ogg"
        # только постоянное усиление: динамический loudnorm испортил бы стык цикла
        gain = MUSIC_LUFS - measure(["-i", str(src)])
        subprocess.run(
            [FFMPEG, "-v", "error", "-y", "-i", str(src), "-map", "0:a", "-map_metadata", "-1",
             # asetpts выравнивает метки времени: в оригинале finale они немонотонны
             "-af", f"asetpts=N/SR/TB,volume={gain:.2f}dB","-ar", str(RATE), "-c:a", "libvorbis", "-q:a", "5",
             "-fflags", "+bitexact", "-flags:a", "+bitexact", str(path)], check=True)
        lufs = measure(["-i", str(path)])
        print(f"{path.name:12} усиление {gain:+.2f} дБ -> {lufs:.1f} LUFS")
        assert abs(lufs - MUSIC_LUFS) <= 0.5, f"{path.name}: громкость вне допуска"


if __name__ == "__main__":
    main()
