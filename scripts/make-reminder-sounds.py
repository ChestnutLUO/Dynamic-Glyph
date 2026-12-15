#!/usr/bin/env python3
"""Make the long-cooldown reminder sounds from nothing but arithmetic.

The sounds are synthesised here, so the app ships no recorded or third-party
audio. Each is a mono 16-bit 44.1 kHz Core Audio file well under the
30 seconds iOS allows a notification sound. Run it on a Mac from the
repository's root; it rewrites the files in place:

    python3 scripts/make-reminder-sounds.py

`afconvert` (part of macOS) turns the generated WAV into CAF.
"""

import math
import struct
import subprocess
import sys
import tempfile
import wave
from pathlib import Path

RATE = 44_100
PEAK = 0.7  # About -3 dBFS, so no sound clips after the system mixes it.
OUTPUT = Path("Apps/DynamicGlyph/Sources/Resources/Sounds")


def silence(seconds):
    return [0.0] * int(RATE * seconds)


def mix(into, sound, at):
    """Adds `sound` into `into` from `at` seconds, growing it as needed."""
    start = int(RATE * at)
    end = start + len(sound)
    if end > len(into):
        into.extend([0.0] * (end - len(into)))
    for index, sample in enumerate(sound):
        into[start + index] += sample


def struck(frequency, seconds, partials, decay, attack=0.004):
    """A struck tone: each partial (ratio, level) fades on its own, the
    higher ones faster, after a short attack that avoids a click."""
    samples = []
    for index in range(int(RATE * seconds)):
        t = index / RATE
        rise = min(1.0, t / attack)
        value = 0.0
        for ratio, level in partials:
            value += level * math.exp(-t / (decay / math.sqrt(ratio))) * math.sin(2 * math.pi * frequency * ratio * t)
        samples.append(rise * value)
    return samples


def beep(frequency, seconds, edge=0.01):
    """A short even tone with soft edges."""
    samples = []
    count = int(RATE * seconds)
    for index in range(count):
        t = index / RATE
        envelope = min(1.0, t / edge, (seconds - t) / edge)
        samples.append(envelope * (math.sin(2 * math.pi * frequency * t)
                                   + 0.18 * math.sin(2 * math.pi * 3 * frequency * t)))
    return samples


def chime():
    """Three rising notes of a major chord, each ringing into the next."""
    sound = silence(1.7)
    partials = [(1, 1.0), (2, 0.28), (3, 0.08)]
    for at, frequency in [(0.0, 783.99), (0.16, 987.77), (0.32, 1174.66)]:
        mix(sound, struck(frequency, 1.3, partials, decay=0.38), at)
    return sound


def pulse():
    """Two pairs of short beeps, like a kitchen timer, but softer."""
    sound = silence(1.1)
    for at in [0.0, 0.16, 0.56, 0.72]:
        mix(sound, beep(1046.5, 0.09), at)
    return sound


def bell():
    """One struck bell, with a bell's hum, tierce, quint and nominal."""
    partials = [(0.5, 0.45), (1, 1.0), (1.2, 0.35), (1.5, 0.25), (2, 0.4), (2.5, 0.12), (3, 0.08)]
    return struck(659.25, 2.6, partials, decay=0.9)


def normalised(samples):
    loudest = max(abs(sample) for sample in samples) or 1.0
    # A 30 ms fade at the end, so a sound cut short never clicks.
    fade = int(RATE * 0.03)
    out = []
    for index, sample in enumerate(samples):
        tail = min(1.0, (len(samples) - index) / fade)
        out.append(int(max(-1.0, min(1.0, sample / loudest * PEAK * tail)) * 32767))
    return out


def write(name, samples):
    OUTPUT.mkdir(parents=True, exist_ok=True)
    target = OUTPUT / f"{name}.caf"
    with tempfile.TemporaryDirectory() as folder:
        source = Path(folder) / f"{name}.wav"
        with wave.open(str(source), "wb") as file:
            file.setnchannels(1)
            file.setsampwidth(2)
            file.setframerate(RATE)
            file.writeframes(b"".join(struct.pack("<h", sample) for sample in normalised(samples)))
        subprocess.run(["afconvert", "-f", "caff", "-d", "LEI16", str(source), str(target)], check=True)
    print(f"{target}: {len(samples) / RATE:.2f} s")


def main():
    if not Path("Apps/DynamicGlyph").is_dir():
        sys.exit("Run this from the repository's root.")
    write("reminder-chime", chime())
    write("reminder-pulse", pulse())
    write("reminder-bell", bell())


if __name__ == "__main__":
    main()
