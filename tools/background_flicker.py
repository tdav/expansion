# Мерцание пыли фона при дробной панораме по серии pan_*.png из tools/background_shots.gd.
#   python tools/background_flicker.py 1600x900 <папка до> <папка после>
# Для 300 самых ярких точек первого кадра — размах яркости пика (окно 9×9) за серию, в долях пика.
# Пыль = яркость минус минимум в окне 9×9 (градиент гладкий). Большие кадры режутся до 1600×900.
import glob
import sys

import numpy as np
from PIL import Image, ImageFilter

size = sys.argv[1]
for folder in sys.argv[2:]:
    frames = []
    for name in sorted(glob.glob(f'{folder}/pan_*_{size}.png')):
        image = Image.open(name).convert('L').crop((0, 0, 1600, 900))
        level = np.asarray(image, float) - np.asarray(image.filter(ImageFilter.MinFilter(9)), float)
        frames.append(np.clip(level, 0, None))
    first = frames[0]
    h, w = first.shape
    ys, xs = np.where(first >= np.percentile(first, 99.9))
    spots = [(y, x) for y, x in zip(ys, xs) if 8 < y < h - 8 and 8 < x < w - 8][:300]
    swings = []
    for y, x in spots:
        peaks = [frame[y - 4:y + 5, x - 4:x + 5].max() for frame in frames]
        swings.append((max(peaks) - min(peaks)) / max(1.0, max(peaks)))
    print(f'{folder}: кадров {len(frames)}, размах пика средний {np.mean(swings):.2f}, худший {np.max(swings):.2f}')
