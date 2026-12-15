#!/usr/bin/env python3
"""Normalizes raw audio assets to IRONHEART standards (Asset Spec 5.1, 9.2, 10).

- SFX: trim leading silence, normalize peak to -3 dBFS, 16-bit 44.1 kHz WAV
  (mono for 3D sources, stereo for UI/cockpit beds).
- Music: normalize to -18 LUFS integrated, stereo OGG Vorbis.
- Ambience: normalize to -24 LUFS integrated, stereo OGG Vorbis.
"""

import argparse
import os
import shutil
import subprocess
import sys


def run(cmd: list[str]) -> None:
    res = subprocess.run(cmd, capture_output=True, text=True)
    if res.returncode != 0:
        print(f"Command failed: {' '.join(cmd)}\n{res.stderr}", file=sys.stderr)
        sys.exit(res.returncode)


def normalize_sfx(src: str, dst: str, channels: int, trim: bool) -> None:
    os.makedirs(os.path.dirname(os.path.abspath(dst)), exist_ok=True)
    if shutil.which("sox"):
        cmd = ["sox", src, "-r", "44100", "-b", "16", "-c", str(channels), dst]
        if trim:
            cmd.extend(["silence", "1", "0.01", "-55d", "reverse", "silence", "1", "0.02", "-60d", "reverse"])
        cmd.extend(["norm", "-3"])
        run(cmd)
    elif shutil.which("ffmpeg"):
        af = "silenceremove=start_periods=1:start_threshold=-55dB,loudnorm=I=-16:TP=-3:LRA=11" if trim else "loudnorm=I=-16:TP=-3:LRA=11"
        run(["ffmpeg", "-y", "-i", src, "-ar", "44100", "-ac", str(channels), "-sample_fmt", "s16", "-af", af, dst])
    else:
        print("normalize_audio: neither sox nor ffmpeg found on PATH", file=sys.stderr)
        sys.exit(2)


def normalize_ogg(src: str, dst: str, lufs: float) -> None:
    os.makedirs(os.path.dirname(os.path.abspath(dst)), exist_ok=True)
    if not shutil.which("ffmpeg"):
        print("normalize_audio: ffmpeg required for OGG loudness normalization", file=sys.stderr)
        sys.exit(2)
    run([
        "ffmpeg", "-y", "-i", src,
        "-ar", "44100", "-ac", "2",
        "-af", f"loudnorm=I={lufs}:TP=-2.0:LRA=11",
        "-c:a", "libvorbis", "-q:a", "6",
        dst,
    ])


def main() -> None:
    ap = argparse.ArgumentParser(description="Normalize audio files to IRONHEART standards.")
    ap.add_argument("--input", required=True)
    ap.add_argument("--output", required=True)
    ap.add_argument("--kind", choices=["sfx_3d", "sfx_ui", "music", "ambience"], default="sfx_3d")
    ap.add_argument("--no-trim", action="store_true")
    args = ap.parse_args()

    if args.kind == "sfx_3d":
        normalize_sfx(args.input, args.output, 1, not args.no_trim)
    elif args.kind == "sfx_ui":
        normalize_sfx(args.input, args.output, 2, not args.no_trim)
    elif args.kind == "music":
        normalize_ogg(args.input, args.output, -18.0)
    elif args.kind == "ambience":
        normalize_ogg(args.input, args.output, -24.0)
    print(f"normalize_audio: wrote {args.output} ({args.kind})")


if __name__ == "__main__":
    main()
