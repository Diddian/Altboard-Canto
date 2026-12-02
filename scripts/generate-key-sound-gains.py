#!/usr/bin/env python3
"""Derive calibrated System Sound assets without changing the source clips."""
import argparse
import math
from pathlib import Path
import struct
import wave

KINDS = ("typing", "modifier", "delete")
GAIN_DB = -11.5


def generate(root: Path):
    gain = 10 ** (GAIN_DB / 20)
    for kind in KINDS:
        source = root / f"altboard-key-{kind}.wav"
        with wave.open(str(source), "rb") as clip:
            params = clip.getparams()
            if (params.nchannels, params.sampwidth, params.framerate, params.comptype) != (1, 2, 44100, "NONE"):
                raise ValueError(f"Unsupported key sound: {source}")
            if not 0 < params.nframes <= 2205:
                raise ValueError(f"Invalid key sound duration: {source}")
            values = struct.unpack(f"<{params.nframes}h", clip.readframes(params.nframes))
        energy = sum(x * x for x in values)
        if not energy or values[0] or values[-1]:
            raise ValueError(f"Invalid key sound endpoints or energy: {source}")
        adjusted = tuple(round(x * gain) for x in values)
        adjusted_energy = sum(x * x for x in adjusted)
        if not 0 < adjusted_energy < energy:
            raise ValueError(f"Invalid attenuation: {kind}")
        if abs(10 * math.log10(adjusted_energy / energy) - GAIN_DB) > 0.05:
            raise ValueError(f"Unexpected gain: {kind}")
        target = root / f"altboard-key-{kind}-calibrated.wav"
        payload = struct.pack(f"<{len(adjusted)}h", *adjusted)
        with wave.open(str(target), "wb") as clip:
            clip.setparams(params)
            clip.writeframes(payload)
        with wave.open(str(target), "rb") as clip:
            if clip.getparams() != params or clip.readframes(params.nframes) != payload:
                raise ValueError(f"Invalid generated sound: {target}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("root", type=Path, nargs="?", default=Path("KeyboardSoundResources"))
    args = parser.parse_args()
    generate(args.root)
    print(f"Verified typing, modifier and Backspace sounds at {GAIN_DB} dB")
