#!/usr/bin/env python3
"""Gera o efeito sintético original da saída do Drible Elástico."""
from __future__ import annotations

import math
import random
import struct
import wave
from pathlib import Path

RATE = 32000
DURATION = 0.34
OUTPUT = Path(__file__).resolve().parent.parent / "game/assets/audio/sfx/elastic_cut.wav"


def generate() -> None:
    rng = random.Random(2718)
    samples = []
    low = 0.0
    for i in range(int(RATE * DURATION)):
        t = i / RATE
        noise = rng.uniform(-1.0, 1.0)
        low = low * 0.84 + noise * 0.16
        # Dois sopros curtos e um acento grave acompanham a mudança de direção.
        first = max(0.0, math.sin(math.pi * t / 0.13)) ** 1.5 if t < 0.13 else 0.0
        second_t = t - 0.12
        second = max(0.0, math.sin(math.pi * second_t / 0.19)) ** 1.3 if 0.0 <= second_t < 0.19 else 0.0
        sweep = math.sin(2.0 * math.pi * (650.0 * t - 550.0 * t * t))
        thump = math.sin(2.0 * math.pi * 125.0 * t) * math.exp(-24.0 * t)
        fade = min(1.0, t / 0.006, (DURATION - t) / 0.025)
        samples.append(((noise - low) * (0.35 * first + 0.55 * second) + 0.20 * sweep * second + 0.18 * thump) * fade)
    peak = max(abs(x) for x in samples) or 1.0
    data = struct.pack("<%dh" % len(samples), *(int(max(-1.0, min(1.0, x / peak * 0.8)) * 32767) for x in samples))
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(OUTPUT), "wb") as out:
        out.setnchannels(1)
        out.setsampwidth(2)
        out.setframerate(RATE)
        out.writeframes(data)
    # Metadados RIFF INFO identificam a origem do áudio gerado.
    raw = OUTPUT.read_bytes()
    value = b"CodeRabbit procedural audio\0"
    item = b"ISFT" + struct.pack("<I", len(value)) + value + (b"\0" if len(value) % 2 else b"")
    payload = b"INFO" + item
    raw += b"LIST" + struct.pack("<I", len(payload)) + payload
    OUTPUT.write_bytes(raw[:4] + struct.pack("<I", len(raw) - 8) + raw[8:])


if __name__ == "__main__":
    generate()
    print(f"Gerado: {OUTPUT.name}")
