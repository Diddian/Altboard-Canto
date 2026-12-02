#!/usr/bin/env python3
"""Derive bounded, attenuated System Sound assets without changing the source clips."""
import argparse
import math
from pathlib import Path
import struct
import wave

KINDS = ("modifier", "delete")
LEVELS = range(2, 31, 2)


def generate(root: Path):
    count = 0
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
        previous_energy = energy
        for level in LEVELS:
            gain = 10 ** (-level / 20)
            adjusted = tuple(round(x * gain) for x in values)
            adjusted_energy = sum(x * x for x in adjusted)
            if not 0 < adjusted_energy < previous_energy or max(map(abs, adjusted)) >= 32767:
                raise ValueError(f"Invalid attenuation: {kind} {level}")
            if abs(10 * math.log10(adjusted_energy / energy) + level) > 0.5:
                raise ValueError(f"Unexpected gain: {kind} {level}")
            target = root / f"altboard-key-{kind}-gain-{level}.wav"
            payload = struct.pack(f"<{len(adjusted)}h", *adjusted)
            with wave.open(str(target), "wb") as clip:
                clip.setparams(params)
                clip.writeframes(payload)
            with wave.open(str(target), "rb") as clip:
                if clip.getparams() != params or clip.readframes(params.nframes) != payload:
                    raise ValueError(f"Invalid generated sound: {target}")
            previous_energy = adjusted_energy
            count += 1
    return count


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("root", type=Path, nargs="?", default=Path("KeyboardSoundResources"))
    args = parser.parse_args()
    print(f"Verified {generate(args.root)} attenuated key sounds")
