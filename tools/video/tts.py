"""Озвучка русского текста моделью Silero TTS в WAV 48 кГц моно, около -16 LUFS.

python tools/video/tts.py --text-file <txt> --out <wav> [--speaker xenia] [--rate 48000]
"""
import argparse
import array
import json
import os
import re
import subprocess
import sys
import tempfile
import textwrap
import warnings
import wave
from pathlib import Path

# numpy модели не нужен, а предупреждение torch о нём только засоряет вывод
warnings.filterwarnings("ignore", message="Failed to initialize NumPy")
warnings.filterwarnings("ignore", category=SyntaxWarning)
import torch

MODEL = Path(__file__).resolve().parent / "models" / "v5_6_ru.pt"
FFMPEG = os.environ.get("FFMPEG", "D:/Install/FFMpeg/ffmpeg")
MAX_CHARS = 800  # длинные предложения режем по пробелам: у модели ограничен размер входа
SENTENCE_PAUSE = 0.3  # с
PARAGRAPH_PAUSE = 0.7  # с
LOUDNORM = "loudnorm=I=-16:TP=-1.5:LRA=11"

parser = argparse.ArgumentParser(description="Озвучка текста голосом Silero")
parser.add_argument("--text-file", required=True, type=Path)
parser.add_argument("--out", required=True, type=Path)
parser.add_argument("--speaker", default="xenia", choices=["aidar", "baya", "eugene", "kseniya", "xenia"])
parser.add_argument("--rate", default=48000, type=int, choices=[8000, 24000, 48000])
parser.add_argument("--timings", type=Path, help="JSON с началом и концом каждого предложения")
parser.add_argument("--tempo", default=1.0, type=float, help="ускорение речи без изменения тона")
args = parser.parse_args()

text = args.text_file.read_text(encoding="utf-8-sig").strip()
if not text:
    sys.exit(f"Пустой текст: {args.text_file}")
# Цифры и латиницу модель молча пропускает, поэтому требуем писать их русскими словами
bad = re.findall(r"[0-9A-Za-z%]+", text)
if bad:
    sys.exit("Запишите русскими словами (модель это не произнесёт): " + ", ".join(bad))
if not MODEL.exists():
    sys.exit(f"Нет модели {MODEL}, см. tools/video/README.md")

torch.set_num_threads(4)
model = torch.package.PackageImporter(str(MODEL)).load_pickle("tts_models", "model")

samples = array.array("h")
timings = []  # для субтитров и привязки действий в видео к речи
for number, paragraph in enumerate(re.split(r"\n\s*\n", text)):
    if samples:
        samples.extend([0] * int(args.rate * (PARAGRAPH_PAUSE - SENTENCE_PAUSE)))
    for sentence in re.split(r"(?<=[.!?…])\s+", " ".join(paragraph.split())):
        for chunk in textwrap.wrap(sentence, MAX_CHARS):
            audio = model.apply_tts(
                text=chunk, speaker=args.speaker, sample_rate=args.rate,
                put_accent=True, put_yo=True, put_stress_homo=True, put_yo_homo=True,
            )
            start = len(samples) / args.rate
            samples.extend((audio.clamp(-1, 1) * 32767).short().tolist())
            timings.append({"p": number, "start": start, "end": len(samples) / args.rate, "text": chunk})
            samples.extend([0] * int(args.rate * SENTENCE_PAUSE))

args.out.parent.mkdir(parents=True, exist_ok=True)
if args.timings:
    for item in timings:
        item["start"] /= args.tempo
        item["end"] /= args.tempo
    args.timings.write_text(json.dumps({"duration": len(samples) / args.rate / args.tempo, "sentences": timings},
                                       ensure_ascii=False, indent=1), encoding="utf-8")
with tempfile.TemporaryDirectory() as tmp:
    raw = Path(tmp) / "raw.wav"
    with wave.open(str(raw), "wb") as wav:
        wav.setnchannels(1)
        wav.setsampwidth(2)
        wav.setframerate(args.rate)
        wav.writeframes(samples.tobytes())

    # Два прохода loudnorm: сначала измеряем, затем нормализуем по измеренному
    base = [FFMPEG, "-hide_banner", "-nostats", "-y", "-i", str(raw), "-af"]
    norm = f"atempo={args.tempo},{LOUDNORM}"
    probe = subprocess.run(base + [norm + ":print_format=json", "-f", "null", "-"],
                           check=True, capture_output=True, text=True, encoding="utf-8", errors="replace")
    stats = json.loads(probe.stderr[probe.stderr.rindex("{"):probe.stderr.rindex("}") + 1])
    measured = (":measured_I={input_i}:measured_TP={input_tp}:measured_LRA={input_lra}"
                ":measured_thresh={input_thresh}:offset={target_offset}:linear=true").format(**stats)
    subprocess.run(base + [norm + measured, "-ar", str(args.rate), "-ac", "1", "-c:a", "pcm_s16le", str(args.out)],
                   check=True, capture_output=True)

print(f"{args.out}: {len(samples) / args.rate / args.tempo:.1f} с, голос {args.speaker}")
