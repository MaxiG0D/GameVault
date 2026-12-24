#!/usr/bin/env python3
"""Find pops in a screen recording: a change made in one frame where everything nearby is still just before and after.

    scripts/find-pops.py recording.mp4 [--ignore x,y,w,h]    (parts of the picture, 0 to 1; repeatable)

Prints the time and place of each pop and exits with 1 if there is any. Needs ffmpeg.
"""
import argparse, array, subprocess, sys

COLS, ROWS, CELL = 24, 24, 8      # the picture is compared in 24 x 24 tiles
SMALLEST, TIMES = 1.5, 4.0        # a pop changes a tile by at least 1.5 levels of 255 (a soft shadow), and 4 times more than what is nearby
REACH = 3                         # tiles around it that must be still, so the edge of a moving picture doesn't count

p = argparse.ArgumentParser()
p.add_argument("video")
p.add_argument("--ignore", action="append", default=[])
a = p.parse_args()
skip = [tuple(map(float, i.split(","))) for i in a.ignore]

W, H = COLS * CELL, ROWS * CELL
raw = subprocess.run(["ffmpeg", "-v", "error", "-i", a.video, "-vf", f"scale={W}:{H}:flags=area,format=gray",
                      "-fps_mode", "passthrough", "-f", "rawvideo", "-"], capture_output=True, check=True).stdout
times = [float(t.split(",")[0]) for t in subprocess.run(
    ["ffprobe", "-v", "error", "-select_streams", "v", "-show_entries", "frame=pts_time", "-of", "csv=p=0", a.video],
    capture_output=True, text=True, check=True).stdout.split()]
frames = [raw[i:i + W * H] for i in range(0, len(raw) - W * H + 1, W * H)]
if len(frames) < 10:
    sys.exit("Too few frames: nothing moved, or the recording failed.")

def tiles(f, g):
    out = [0] * (COLS * ROWS)
    for y in range(H):
        row = y // CELL * COLS
        for x in range(W):
            out[row + x // CELL] += abs(f[y * W + x] - g[y * W + x])
    return [v / CELL ** 2 for v in out]

diffs = [d for f, g in zip(frames, frames[1:]) if max(d := tiles(f, g)) > 0.3]
stamps = [t for t, f, g in zip(times[1:], frames, frames[1:]) if max(tiles(f, g)) > 0.3]

def spread(d):
    """Each tile takes the strongest change within REACH tiles."""
    rows = [[max(d[r * COLS + max(0, c - REACH):r * COLS + min(COLS, c + REACH + 1)]) for c in range(COLS)] for r in range(ROWS)]
    return [max(rows[k][c] for k in range(max(0, r - REACH), min(ROWS, r + REACH + 1))) for r in range(ROWS) for c in range(COLS)]

around = [spread(d) for d in diffs]
pops = 0
for i, d in enumerate(diffs):
    near = [around[j] for j in range(max(0, i - 2), min(len(diffs), i + 3)) if j != i]
    hit = [c for c, v in enumerate(d) if v > SMALLEST and v > TIMES * max((n[c] for n in near), default=0)
           and not any(x <= (c % COLS + .5) / COLS <= x + w and y <= (c // COLS + .5) / ROWS <= y + h for x, y, w, h in skip)]
    if hit:
        pops += 1
        xs, ys = [c % COLS for c in hit], [c // COLS for c in hit]
        print(f"pop at {stamps[i]:.2f}s: {len(hit)} tiles, x {min(xs)/COLS:.2f}-{(max(xs)+1)/COLS:.2f}, "
              f"y {min(ys)/ROWS:.2f}-{(max(ys)+1)/ROWS:.2f}, strength {max(d[c] for c in hit):.0f}")
print(f"{pops} pops in {len(frames)} frames")
sys.exit(1 if pops else 0)
