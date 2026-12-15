"""Generate the chomp the player's rat makes eating cheese
(mainGame/Sounds/sfx_chomp.wav).

Two quick bites: each a short burst of smoothed noise (the crunch) over a
low falling thump, with a fast attack and an exponential tail. Seeded, so
re-running it writes the same file.

Run from the repo root:

    python tools/make_chomp.py
"""

import math
import os
import random
import struct
import wave

OUT = os.path.join("mainGame", "Sounds", "sfx_chomp.wav")
RATE = 22050
BITES = [(0.000, 1.0), (0.085, 0.8)]   # (start seconds, loudness)
BITE_LEN = 0.06
TOTAL = 0.16
PEAK = 0.55                             # of full scale


def main():
    rng = random.Random(7)
    n = int(TOTAL * RATE)
    out = [0.0] * n
    for start, loud in BITES:
        s0 = int(start * RATE)
        smooth = 0.0
        for i in range(int(BITE_LEN * RATE)):
            t = i / RATE
            env = min(1.0, t / 0.003) * math.exp(-t / 0.018)
            # one-pole low-pass on white noise: a crunch rather than a hiss
            smooth += 0.35 * (rng.uniform(-1, 1) - smooth)
            thump = math.sin(2 * math.pi * (180 - 900 * t) * t)
            if s0 + i < n:
                out[s0 + i] += loud * env * (0.75 * smooth * 2.2 + 0.45 * thump)
    peak = max(abs(v) for v in out) or 1
    frames = b"".join(struct.pack("<h", int(v / peak * PEAK * 32767)) for v in out)
    with wave.open(OUT, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(frames)
    print("wrote", OUT)


if __name__ == "__main__":
    main()
