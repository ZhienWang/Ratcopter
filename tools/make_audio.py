"""The game's 16-bit-style music and sound effects.

Music comes from the sibling ImageGenFarm project's ACE-Step; the effects
are synthesised here from square, triangle and noise voices, the way 16-bit
console effects were made. (AudioLDM2 from the farm was tried for them and
gave diffuse noise rather than clean chip tones -- several different prompts
came out nearly the same.)

Run with ImageGenFarm's Python:

    ..\\ImageGenFarm\\.venv\\Scripts\\python.exe tools/make_audio.py render music
    ..\\ImageGenFarm\\.venv\\Scripts\\python.exe tools/make_audio.py install

`render` writes WAV candidates (two seeds each) to
ImageGenFarm/outputs/ratcopter/audio/ and skips files that already exist.
`install` takes the seeds in PICK, makes each theme loop (its tail is
crossfaded into its head), trims the jingles, synthesises the effects, and
writes MP3s to mainGame/Sounds -- MP3 because the browser build cannot
decode the old .caf/.aif effects. Pick music by listening.
"""

import os
import subprocess
import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parent.parent
SOUNDS = ROOT / "mainGame" / "Sounds"
FARM = ROOT.parent / "ImageGenFarm"
OUT = FARM / "outputs" / "ratcopter" / "audio"
os.environ.setdefault("HF_HOME", str(FARM / "models" / "huggingface"))
os.environ.setdefault("HF_HUB_OFFLINE", "1")
sys.path.insert(0, str(FARM))

STYLE = ("16-bit video game music, 90s console era chiptune, instrumental, bright square "
         "wave lead, punchy synth bass, crisp drum machine, catchy upbeat major-key melody")

# name -> (prompt, seconds, bpm, key, seconds kept on install or None = loop it all)
MUSIC = {
    "menu": ("character select theme, energetic and bouncy, " + STYLE, 40, 140, "C major", None),
    "race_americas": ("fast racing level theme with carnival samba percussion, " + STYLE,
                      60, 160, "D major", None),
    "race_europe": ("fast racing level theme with a cheerful accordion-like lead, " + STYLE,
                    60, 150, "G major", None),
    "race_asia": ("fast racing level theme with a pentatonic melody and taiko drums, " + STYLE,
                  60, 155, "A minor", None),
    "win": ("short triumphant victory fanfare, " + STYLE, 10, 130, "C major", 5.0),
    "lose": ("short game over jingle, descending melody, sad but cute, " + STYLE,
             10, 90, "C minor", 4.5),
}

SEEDS = (11, 23, 37)
# picked by a static/tempo screen (flatness, onset tempo), not by ear
PICK = {"menu": 23, "race_americas": 23, "race_europe": 11, "race_asia": 23, "win": 23, "lose": 11}


def wav_path(name, seed):
    return OUT / f"{name}_s{seed}.wav"


# ---------------------------------------------------------------- render

def render_music():
    import soundfile as sf
    import torch
    from diffusers import AceStepPipeline

    # same setup as ImageGenFarm/generate_music.py (group offload, not
    # sequential -- that one decodes to static), loaded once for the batch
    pipe = AceStepPipeline.from_pretrained("ACE-Step/acestep-v15-xl-turbo-diffusers",
                                           dtype=torch.bfloat16, use_safetensors=True,
                                           local_files_only=True)
    pipe.transformer.enable_group_offload(onload_device=torch.device("cuda"),
                                          offload_device=torch.device("cpu"),
                                          offload_type="leaf_level", use_stream=True)
    for name in ("vae", "text_encoder", "condition_encoder"):
        getattr(pipe, name).to("cuda")
    pipe.vae.enable_tiling()
    OUT.mkdir(parents=True, exist_ok=True)
    for name, (prompt, secs, bpm, key, _) in MUSIC.items():
        for seed in SEEDS[:2]:
            path = wav_path(name, seed)
            if path.exists():
                continue
            print("render", path.name, flush=True)
            audio = pipe(prompt=prompt, lyrics="[Instrumental]", audio_duration=secs,
                         vocal_language="en", bpm=bpm, keyscale=key, num_inference_steps=8,
                         guidance_scale=1.0,
                         generator=torch.Generator(device="cpu").manual_seed(seed)).audios[0]
            sf.write(path, audio.detach().cpu().float().numpy().T, pipe.sample_rate, subtype="PCM_16")


# ---------------------------------------------------------------- chip synth

RATE = 44100


def t_of(secs):
    return np.arange(int(secs * RATE)) / RATE


def phase(freq):
    """Running phase for a frequency curve (array or scalar) over its length."""
    return np.cumsum(np.broadcast_to(freq, freq.shape) / RATE)


def square(freq, duty=0.5):
    return np.where(phase(freq) % 1.0 < duty, 1.0, -1.0)


def triangle(freq):
    ph = phase(freq) % 1.0
    return 4 * np.abs(ph - 0.5) - 1


def noise(secs, hold_hz, seed=1):
    """Sample-and-hold noise; a lower hold rate is a lower, rougher hiss.
    `hold_hz` may sweep (array)."""
    rng = np.random.default_rng(seed)
    n = int(secs * RATE)
    hold = np.broadcast_to(hold_hz, (n,)) if np.ndim(hold_hz) else np.full(n, hold_hz)
    steps = np.floor(np.cumsum(hold / RATE)).astype(int)
    vals = rng.uniform(-1, 1, steps[-1] + 2)
    return vals[steps]


def env(secs, attack=0.003, decay=None, sustain=1.0, curve=2.0):
    t = t_of(secs)
    e = np.clip(t / max(attack, 1e-4), 0, 1)
    d = secs - attack if decay is None else decay
    tail = np.clip(1 - (t - attack) / max(d, 1e-4), 0, 1) ** curve
    return e * (sustain + (1 - sustain) * tail) if decay is not None and sustain < 1 else e * tail


def slide(a, b, secs, curve=1.0):
    return a + (b - a) * (t_of(secs) / secs) ** curve


def seq(notes, voice=square, gap=0.0, **kw):
    """Back-to-back (freq, secs) notes, each with a short decay."""
    out = []
    for f, d in notes:
        out.append(voice(np.full(int(d * RATE), f), **kw) * env(d, decay=d, curve=1.2))
        if gap:
            out.append(np.zeros(int(gap * RATE)))
    return np.concatenate(out)


def mix(*parts):
    n = max(len(p) for p, _ in parts)
    out = np.zeros(n)
    for p, g in parts:
        out[:len(p)] += p * g
    return out


def lowpass(x, cutoff=6000):
    """One-pole smoothing: takes the harsh edge off raw square waves."""
    a = np.exp(-2 * np.pi * cutoff / RATE)
    y = np.empty_like(x)
    acc = 0.0
    for i, v in enumerate(x):
        acc = (1 - a) * v + a * acc
        y[i] = acc
    return y


def sfx_bank():
    C5, E5, G5, C6, E6, G6, C7 = 523.3, 659.3, 784.0, 1046.5, 1318.5, 1568.0, 2093.0
    bank = {}
    d = 0.14
    bank["flap"] = square(slide(380, 950, d, 0.6), 0.25) * env(d, decay=d)
    bank["coin"] = np.concatenate([square(np.full(int(0.06 * RATE), 987.8)) * 0.9,
                                   square(np.full(int(0.32 * RATE), 1318.5)) * env(0.32, decay=0.32, curve=1.5)])
    d = 0.6
    bank["crash"] = mix((noise(d, slide(9000, 700, d)) * env(d, decay=d, curve=1.6), 0.8),
                        (square(slide(320, 50, d, 0.7), 0.5) * env(d, decay=d), 0.45))
    d = 0.42
    bank["dash"] = mix((noise(d, slide(14000, 1500, d)) * env(d, attack=0.04, decay=d), 0.65),
                       (square(slide(1400, 260, d), 0.125) * env(d, decay=d), 0.3))
    bank["select"] = square(np.full(int(0.05 * RATE), 1760.0), 0.25) * env(0.05, decay=0.05, curve=1)
    bank["confirm"] = seq([(C6, 0.05), (E6, 0.05), (G6, 0.05), (C7, 0.2)], square, duty=0.25)
    bank["powerup"] = mix((seq([(f, 0.045) for f in (C5, E5, G5, C6, E6, G6, C7, G6, C7)], square, duty=0.5), 0.6),
                          (seq([(f / 2, 0.045) for f in (C5, E5, G5, C6, E6, G6, C7, G6, C7)], triangle), 0.5))
    d = 0.45
    bank["slam"] = mix((square(slide(260, 38, d, 0.5), 0.5) * env(d, decay=d, curve=1.3), 0.7),
                       (noise(d, slide(3000, 400, d), seed=3) * env(d, decay=0.3, curve=2), 0.6))
    d = 1.3
    vib = 1 + 0.012 * np.sin(2 * np.pi * 6 * t_of(d))
    bank["vs"] = mix((noise(d, slide(6000, 300, d), seed=5) * env(d, decay=0.5, curve=2), 0.7),
                     (square(110 * vib, 0.5) * env(d, attack=0.01, decay=d, curve=1.4), 0.45),
                     (square(165 * vib, 0.5) * env(d, attack=0.01, decay=d, curve=1.4), 0.35),
                     (triangle(55 * vib) * env(d, decay=d), 0.6))
    d = 1.8
    whirr = 0.55 + 0.45 * np.sign(np.sin(2 * np.pi * 28 * t_of(d)))
    bank["fly"] = mix((square(slide(150, 190, d), 0.125) * whirr, 0.5),
                      (noise(d, 2200, seed=7) * whirr, 0.18)) * np.minimum(env(d, attack=0.25, decay=d, curve=0.8), 1)
    return {k: lowpass(v.astype(np.float64), 7000) for k, v in bank.items()}


# ---------------------------------------------------------------- install

def ffmpeg():
    import imageio_ffmpeg
    return imageio_ffmpeg.get_ffmpeg_exe()


def to_mp3(samples, rate, dest, bitrate):
    import soundfile as sf
    tmp = dest.with_suffix(".tmp.wav")
    sf.write(tmp, samples, rate, subtype="PCM_16")
    subprocess.run([ffmpeg(), "-y", "-loglevel", "error", "-i", str(tmp), "-ar", "44100",
                    "-b:a", bitrate, str(dest)], check=True)
    tmp.unlink()


def normalise(x, peak=0.89):
    m = np.abs(x).max()
    return x * (peak / m) if m > 0 else x


def fade(x, rate, fin=0.0, fout=0.0):
    x = x.copy()
    n_in, n_out = int(fin * rate), int(fout * rate)
    if n_in:
        x[:n_in] *= np.linspace(0, 1, n_in)[:, None] if x.ndim > 1 else np.linspace(0, 1, n_in)
    if n_out:
        ramp = np.linspace(1, 0, n_out)
        x[-n_out:] *= ramp[:, None] if x.ndim > 1 else ramp
    return x


def make_loop(x, rate, xfade=1.5):
    """Crossfade the last `xfade` seconds into the first, so the track can
    repeat without a click or a hard stop (it still restarts the phrase)."""
    n = int(xfade * rate)
    head, body, tail = x[:n], x[n:-n], x[-n:]
    t = np.linspace(0, 1, n)[:, None]
    return np.concatenate([tail * (1 - t) + head * t, body])


def install():
    import soundfile as sf
    for name, (*_, keep) in MUSIC.items():
        x, rate = sf.read(wav_path(name, PICK[name]))
        if keep:
            x = fade(normalise(x[:int(keep * rate)]), rate, fout=1.2)
        else:
            x = normalise(make_loop(x, rate))
        to_mp3(x, rate, SOUNDS / f"music_{name}.mp3", "112k")
        print("music", name)
    for name, x in sfx_bank().items():
        x = fade(normalise(x), RATE, fout=0.01)
        to_mp3(x, RATE, SOUNDS / f"sfx16_{name}.mp3", "96k")
        print("sfx", name)


if __name__ == "__main__":
    cmd = sys.argv[1:]
    if cmd[:1] == ["render"]:
        {"music": render_music}[cmd[1]]()
    elif cmd[:1] == ["install"]:
        install()
    else:
        sys.exit(__doc__)
