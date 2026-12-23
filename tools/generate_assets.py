#!/usr/bin/env python3
"""LAST STOP - procedural asset generator (v2).

Textures  -> assets/textures/4k/*.jpg   (4096x4096 albedo)
             assets/textures/2k/*.jpg   (2048x2048 albedo, downscaled from the 4K)
             assets/textures/normal/*_n.jpg (2048x2048 normal maps)
Audio     -> assets/audio/*.wav

Usage (from the project root):
    python3 tools/generate_assets.py textures            # all textures
    python3 tools/generate_assets.py textures --only brick,bark
    python3 tools/generate_assets.py audio
    python3 tools/generate_assets.py all
Options:  --size 4096   (native generation size, default 4096)

Needs numpy + Pillow. 4K generation needs ~3 GB RAM.
"""
import argparse
import gc
import os
import sys
import time
import wave

import numpy as np
from PIL import Image

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
TEX = os.path.join(ROOT, "assets", "textures")
AUD = os.path.join(ROOT, "assets", "audio")
for d in (os.path.join(TEX, "4k"), os.path.join(TEX, "2k"), os.path.join(TEX, "normal"), AUD):
    os.makedirs(d, exist_ok=True)

F32 = np.float32
WEAR = 0.2   # set with --wear. 0 = clean new surfaces, 1 = decayed
W = WEAR


# ------------------------------------------------------------------ noise
def tnoise(n, cx, cy, r):
    """Tileable value noise with cx x cy lattice cells (float32, 0..1)."""
    cx = int(max(2, min(cx, n // 2)))
    cy = int(max(2, min(cy, n // 2)))
    g = r.random((cy, cx), dtype=F32)
    xs = np.arange(n, dtype=F32) * (cx / n)
    ys = np.arange(n, dtype=F32) * (cy / n)
    x0 = xs.astype(np.int32)
    y0 = ys.astype(np.int32)
    fx = xs - x0
    fy = ys - y0
    fx = fx * fx * (3 - 2 * fx)
    fy = fy * fy * (3 - 2 * fy)
    x0 %= cx
    y0 %= cy
    x1 = (x0 + 1) % cx
    y1 = (y0 + 1) % cy
    g0 = g[y0]
    g1 = g[y1]
    a = g0[:, x0] * (1 - fx) + g0[:, x1] * fx
    b = g1[:, x0] * (1 - fx) + g1[:, x1] * fx
    return (a * (1 - fy[:, None]) + b * fy[:, None]).astype(F32)


def fbm(n, cells, octaves, r, gain=0.5):
    out = np.zeros((n, n), F32)
    amp, tot = 1.0, 0.0
    for o in range(octaves):
        c = cells * (2 ** o)
        if c > n // 2:
            break
        out += amp * tnoise(n, c, c, r)
        tot += amp
        amp *= gain
    return out / max(tot, 1e-6)


def sstep(a, b, x):
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return (t * t * (3.0 - 2.0 * t)).astype(F32)


def blur(m, passes=1):
    for _ in range(passes):
        m = (m + np.roll(m, 1, 0) + np.roll(m, -1, 0) + np.roll(m, 1, 1) + np.roll(m, -1, 1)) * F32(0.2)
    return m


def crack_mask(n, r, count, vertical=True, width=1, steps=None):
    m = np.zeros((n, n), F32)
    steps = steps or n // 2
    for _ in range(count):
        x = int(r.integers(0, n))
        y = int(r.integers(0, n))
        drift = np.cumsum(r.integers(-2, 3, steps))
        main = y + np.arange(steps)
        side = x + drift
        a, b = (main % n, side % n) if vertical else (side % n, main % n)
        for w in range(-width, width + 1):
            if vertical:
                m[a, (b + w) % n] = 1.0
            else:
                m[(a + w) % n, b] = 1.0
    return m


def scratch_mask(n, r, count, minlen=120, maxlen=700):
    m = np.zeros((n, n), F32)
    for _ in range(count):
        x0 = int(r.integers(0, n))
        y0 = int(r.integers(0, n))
        ang = float(r.uniform(0, np.pi))
        ln = int(r.integers(minlen, maxlen))
        t = np.arange(ln)
        xs = (x0 + t * np.cos(ang)).astype(int) % n
        ys = (y0 + t * np.sin(ang)).astype(int) % n
        m[ys, xs] = 1.0
        m[ys, (xs + 1) % n] = 0.6
    return m


def rgb(rc, gc, bc):
    return np.stack([rc, gc, bc], axis=-1).astype(F32)


# --------------------------------------------------------------- textures
def t_grass(n, r):
    big = fbm(n, 5, 4, r)
    blades = 0.6 * tnoise(n, n // 6, 40, r) + 0.4 * tnoise(n, n // 3, 90, r)
    fine = fbm(n, n // 8, 2, r)
    dirt = sstep(0.58, 0.72, fbm(n, 7, 5, r))
    L = 0.30 + 0.30 * big + 0.28 * blades + 0.12 * fine
    L *= 1 - 0.25 * dirt
    alb = rgb(L * (1.0 + 0.12 * dirt), L * (1.02 - 0.08 * dirt), L * (0.92 - 0.1 * dirt))
    return alb, 0.6 * blades + 0.4 * fine - 0.3 * dirt


def t_concrete(n, r):
    big = fbm(n, 3, 5, r)
    blot = fbm(n, 22, 4, r)
    grain = fbm(n, n // 4, 2, r)
    pores = sstep(0.80, 0.90, tnoise(n, n // 5, n // 5, r))
    stain = sstep(0.55, 0.80, tnoise(n, 70, 5, r)) * W * 2
    cr = blur(crack_mask(n, r, max(1, int(7 * W * 2)), True, 1), 2)
    white = r.random((n, n), dtype=F32)
    L = (0.42 + 0.35 * big) * (0.8 + 0.4 * blot) * (1 - 0.35 * stain) * (1 - 0.55 * pores) * (1 - 0.6 * cr)
    L += 0.08 * (grain - 0.5) + 0.03 * (white - 0.5)
    alb = rgb(L * 1.0, L * 0.98, L * 0.94)
    return alb, 0.1 * big + 0.5 * grain - 0.5 * pores - 0.9 * cr + 0.15 * white


def t_plaster(n, r):
    peel = sstep(0.67 + 0.12 * (1 - W), 0.71 + 0.12 * (1 - W), fbm(n, 5, 6, r) + 0.08 * fbm(n, n // 16, 2, r))
    big = fbm(n, 4, 4, r)
    grain = fbm(n, n // 6, 2, r)
    streak = sstep(0.55, 0.85, tnoise(n, 80, 5, r))
    yy = (np.arange(n, dtype=F32) / n)[:, None]
    mildew = sstep(0.55, 0.8, fbm(n, 10, 4, r)) * yy * yy
    top = 0.80 + 0.12 * big + 0.05 * (grain - 0.5)
    under = 0.55 + 0.2 * fbm(n, 12, 4, r)
    L = (top * (1 - peel) + under * peel) * (1 - 0.14 * W * streak) * (1 - 0.4 * mildew)
    R = L * (1.0 - 0.0 * peel + 0.2 * peel) * (1 - 0.25 * mildew)
    G = L * (0.98 - 0.12 * peel) * (1 - 0.1 * mildew)
    B = L * (0.93 - 0.18 * peel) * (1 - 0.3 * mildew)
    return rgb(R, G, B), 0.3 * grain - 0.6 * peel + 0.1 * big


def _planks(n, r, count, paint_cover, wood_tone):
    ph = n // count
    idx = np.arange(n)
    yy = idx.astype(F32)[:, None]
    pidx = (idx // ph)
    v = ((idx % ph) / ph).astype(F32)[:, None]
    rb = r.uniform(0.72, 1.0, count).astype(F32)[pidx][:, None]
    warp = fbm(n, 2, 4, r)
    gline = 0.5 + 0.5 * np.sin(yy * (2 * np.pi * 40.0 / ph) + warp * 26.0)
    fib = tnoise(n, 6, n // 3, r)
    pm = sstep(1 - paint_cover - 0.05, 1 - paint_cover + 0.05, fbm(n, 4, 6, r))
    gv = 1 - 0.75 * (1 - sstep(0.0, 0.03, v))
    shade = 0.72 + 0.28 * sstep(0.0, 0.2, v)
    Lw = (0.28 + 0.22 * gline + 0.2 * fib) * rb
    Lp = (0.80 + 0.1 * fib) * (0.92 + 0.08 * gline) * rb
    L = (Lw * (1 - pm) + Lp * pm) * gv * shade
    L *= 0.85 + 0.15 * fbm(n, 12, 4, r)
    wr, wg, wb = wood_tone
    alb = rgb(L * (1 - (1 - pm) * (1 - wr)), L * (1 - (1 - pm) * (1 - wg)), L * (1 - (1 - pm) * (1 - wb)))
    h = -0.8 * (1 - sstep(0.0, 0.03, v)) + 0.15 * gline + 0.1 * pm
    return alb, h.astype(F32)


def t_siding(n, r):
    return _planks(n, r, 8, min(0.99, 0.88 + 0.12 * (1 - W)), (1.0, 0.82, 0.62))


def t_floor(n, r):
    alb, h = _planks(n, r, 8, 0.15, (1.0, 0.78, 0.55))
    sc = scratch_mask(n, r, 80, 80, 500)
    alb *= (1 - 0.25 * sc)[..., None]
    alb = np.ascontiguousarray(alb.transpose(1, 0, 2))
    return alb, np.ascontiguousarray(h.T)


def _tile_grid(n, rows, per):
    th, tw = n // rows, n // per
    yy = np.arange(n, dtype=np.int32)[:, None]
    xx = np.arange(n, dtype=np.int32)[None, :]
    row = yy // th
    vy = yy % th
    off = (row % 2) * (tw // 2)
    xs = (xx + off) % n
    col = xs // tw
    vx = xs % tw
    return th, tw, row, vy, vx, (row * per + col)


def t_brick(n, r):
    rows, per = 16, 8
    th, tw, row, vy, vx, bid = _tile_grid(n, rows, per)
    m = max(6, n // 150)
    dx = np.minimum(vx, tw - 1 - vx)
    dy = np.minimum(vy, th - 1 - vy)
    edge = np.minimum(dx, dy).astype(F32)
    edge += (fbm(n, n // 16, 2, r) - 0.5) * m * 1.4
    bm = sstep(m - 2.0, m + 2.0, edge)
    rv = r.random(rows * per, dtype=F32)[bid]
    rv2 = r.random(rows * per, dtype=F32)[bid]
    del edge, dx, dy, bid, row, vy, vx
    grain = fbm(n, n // 8, 2, r)
    lb = 0.45 + 0.35 * rv + 0.12 * fbm(n, 40, 4, r) + 0.06 * (grain - 0.5)
    lm = 0.78 + 0.12 * grain
    soot = sstep(0.5, 0.8, tnoise(n, 80, 6, r)) * 0.15 * W
    L = (bm * lb + (1 - bm) * lm) * (1 - soot)
    R = L * (bm * 1.0 + (1 - bm) * 0.97)
    G = L * (bm * (0.82 + 0.12 * rv2) + (1 - bm) * 0.95)
    B = L * (bm * (0.74 + 0.12 * rv2) + (1 - bm) * 0.90)
    h = bm * (0.55 + 0.25 * rv + 0.15 * grain) + (1 - bm) * 0.1
    return rgb(R, G, B), h


def t_roof(n, r):
    rows, per = 16, 8
    th, tw, row, vy, vx, bid = _tile_grid(n, rows, per)
    v01 = vy.astype(F32) / th
    shade = 1 - 0.4 * (1 - sstep(0.0, 0.28, v01))
    curve = 0.82 + 0.18 * np.sin(np.pi * vx.astype(F32) / tw)
    rv = r.random(rows * per, dtype=F32)[bid]
    del bid, row, vy, vx
    moss = sstep(0.64 + 0.12 * (1 - W), 0.72 + 0.12 * (1 - W), fbm(n, 6, 5, r))
    streak = sstep(0.55, 0.85, tnoise(n, 90, 6, r)) * 0.2 * W
    L = (0.35 + 0.3 * rv) * shade * curve * (0.8 + 0.4 * fbm(n, 30, 4, r)) * (1 - streak)
    alb = rgb(L * (1 - 0.3 * moss), L * (1 - 0.05 * moss), L * (1 - 0.45 * moss))
    return alb, shade * 0.6 + 0.2 * rv


def t_metal(n, r):
    xx = np.arange(n, dtype=F32)[None, :]
    prof = np.sin(2 * np.pi * 8 * xx / n)
    grain = fbm(n, n // 6, 3, r)
    rust_m = sstep(0.55 + 0.2 * (1 - W), 0.63 + 0.2 * (1 - W), fbm(n, 5, 6, r) + 0.12 * (tnoise(n, n // 10, n // 10, r) - 0.5))
    drip = sstep(0.55, 0.85, tnoise(n, 160, 5, r)) * sstep(0.3, 0.6, fbm(n, 4, 3, r)) * W
    rust = np.clip(rust_m + 0.6 * drip, 0, 1)
    rl = 0.35 + 0.35 * fbm(n, 60, 4, r)
    Lm = (0.62 + 0.22 * prof + 0.1 * (grain - 0.5))
    R = Lm * (1 - rust) + rl * rust
    G = Lm * (1 - rust) + rl * 0.45 * rust
    B = Lm * (1 - rust) * 1.02 + rl * 0.18 * rust
    h = 0.5 + 0.3 * prof + 0.2 * rust * (grain - 0.5) - 0.2 * rust
    return rgb(R, G, B), h


def t_asphalt(n, r):
    xx = np.arange(n, dtype=F32)[None, :] / n
    yy = np.arange(n, dtype=F32)[:, None] / n
    stones = sstep(0.78, 0.90, tnoise(n, n // 3, n // 3, r))
    fine = fbm(n, n // 4, 2, r)
    mid = fbm(n, 12, 5, r)
    L = 0.15 + 0.08 * mid + 0.05 * (fine - 0.5) + 0.28 * stones * (0.6 + 0.4 * fine)
    L = L + 0.03 * np.exp(-((xx - 0.28) / 0.06) ** 2) + 0.03 * np.exp(-((xx - 0.72) / 0.06) ** 2)
    cr = blur(crack_mask(n, r, max(1, int(5 * W * 2)), True, 1), 1)
    L = L * (1 - 0.55 * cr)
    for _ in range(3):
        x0, y0 = int(r.integers(0, n // 2)), int(r.integers(0, n // 2))
        L[y0:y0 + n // 5, x0:x0 + n // 3] *= 0.92
    stain = sstep(0.68, 0.78, fbm(n, 5, 5, r))
    L = L * (1 - 0.35 * W * stain)
    wear = sstep(0.12, 0.35, fbm(n, 26, 5, r))
    edge = (np.abs(xx - 0.065) < 0.013) | (np.abs(xx - 0.935) < 0.013)
    dash = ((yy * 2) % 1.0) < 0.5
    center = (np.abs(xx - 0.5) < 0.012) & dash
    a_w = edge.astype(F32) * wear * 0.9
    a_y = center.astype(F32) * wear * 0.9
    R = L * (1 - a_w - a_y) + 0.78 * a_w + 0.82 * a_y
    G = L * (1 - a_w - a_y) + 0.78 * a_w + 0.66 * a_y
    B = L * 1.06 * (1 - a_w - a_y) + 0.74 * a_w + 0.14 * a_y
    h = stones * 0.5 + fine * 0.3 - cr * 0.8 + 0.2 * a_w
    return rgb(R, G, B), h


def t_bark(n, r):
    ridge = 0.5 * tnoise(n, 40, 3, r) + 0.3 * tnoise(n, 90, 5, r) + 0.2 * tnoise(n, 200, 10, r)
    lichen = sstep(0.66, 0.74, fbm(n, 9, 5, r))
    L = (0.12 + 0.6 * ridge ** 1.2) * (0.8 + 0.4 * fbm(n, n // 8, 2, r))
    L = L * (1 - lichen) + 0.5 * lichen
    return rgb(L * (1.0 - 0.2 * lichen), L * (0.88 + 0.1 * lichen), L * (0.75 - 0.0 * lichen)), ridge


def t_leaves(n, r):
    needles = 0.5 * tnoise(n, n // 7, 60, r) + 0.5 * tnoise(n, 60, n // 7, r)
    big = fbm(n, 10, 4, r)
    gaps = sstep(0.2, 0.35, needles)
    L = (0.12 + 0.5 * needles) * (0.6 + 0.6 * big) * (0.5 + 0.5 * gaps)
    return rgb(L * 0.85, L * 1.0, L * 0.8), needles


def t_car(n, r):
    sun = fbm(n, 3, 4, r)
    peel = sstep(0.64 + 0.12 * (1 - W), 0.68 + 0.12 * (1 - W), fbm(n, 6, 6, r))
    core = fbm(n, 9, 6, r) + 0.2 * (fbm(n, n // 20, 3, r) - 0.5)
    rust_m = sstep(0.66 + 0.15 * (1 - W), 0.72 + 0.15 * (1 - W), core)
    bloom = sstep(0.60 + 0.15 * (1 - W), 0.72 + 0.15 * (1 - W), core)
    orange = 0.5 * fbm(n, n // 10, 3, r) + 0.5 * tnoise(n, 40, 40, r)
    paint = 0.55 + 0.2 * sun + 0.04 * (fbm(n, n // 5, 2, r) - 0.5)
    paint = paint * (1 + 0.18 * peel)
    sc = scratch_mask(n, r, max(4, int(70 * W)))
    paint = paint * (1 - 0.35 * sc) + 0.2 * sc * 0.0
    dirt = np.clip((sstep(0.45, 0.8, tnoise(n, 110, 6, r)) * 0.35 + 0.15 * fbm(n, 14, 5, r)) * (0.4 + W), 0, 0.7)
    Rr = 0.62 + 0.2 * orange
    Gr = 0.30 + 0.12 * orange
    Br = 0.12 + 0.06 * orange
    ring = 1 - 0.25 * (bloom - rust_m)
    R = (paint * (1 - rust_m) + Rr * rust_m) * ring
    G = (paint * (1 - rust_m) + Gr * rust_m) * ring
    B = (paint * (1 - rust_m) + Br * rust_m) * ring
    R = R * (1 - dirt * 0.55)
    G = G * (1 - dirt * 0.65)
    B = B * (1 - dirt * 0.80)
    h = 0.2 * fbm(n, n // 5, 2, r) + 0.4 * rust_m * orange - 0.25 * peel - 0.3 * sc
    return rgb(R, G, B), h


# name -> (function, normal strength, seed)
TEXTURES = {
    "grass": (t_grass, 0.9, 1),
    "concrete": (t_concrete, 1.0, 2),
    "plaster": (t_plaster, 0.8, 3),
    "wood_siding": (t_siding, 1.0, 4),
    "brick": (t_brick, 1.2, 5),
    "roof_tiles": (t_roof, 1.1, 6),
    "wood_floor": (t_floor, 0.9, 7),
    "metal": (t_metal, 1.1, 8),
    "asphalt": (t_asphalt, 1.0, 9),
    "bark": (t_bark, 1.3, 10),
    "leaves": (t_leaves, 0.0, 11),
    "car_paint": (t_car, 0.9, 12),
}


def down2(a):
    n = a.shape[0]
    if a.ndim == 3:
        return a.reshape(n // 2, 2, n // 2, 2, a.shape[2]).mean(axis=(1, 3)).astype(F32)
    return a.reshape(n // 2, 2, n // 2, 2).mean(axis=(1, 3)).astype(F32)


def normal_map(h, strength):
    dx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * 0.5
    dy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * 0.5
    s = strength * 0.45 / (float(np.std(dx)) + 1e-6)
    nx, ny = -dx * s, dy * s
    ln = np.sqrt(nx * nx + ny * ny + 1.0)
    return rgb(nx / ln * 0.5 + 0.5, ny / ln * 0.5 + 0.5, 1.0 / ln * 0.5 + 0.5)


def save_jpg(path, arr, q):
    u8 = (np.clip(arr, 0, 1) * 255 + 0.5).astype(np.uint8)
    Image.fromarray(u8).save(path, quality=q, optimize=True)


def make_textures(only, size):
    names = only or list(TEXTURES.keys())
    for name in names:
        fn, nstr, seed = TEXTURES[name]
        t0 = time.time()
        r = np.random.default_rng(seed)
        alb, h = fn(size, r)
        h = h.astype(F32)
        if size >= 4096:
            save_jpg(os.path.join(TEX, "4k", name + ".jpg"), alb, 88)
            a2, h2 = down2(alb), down2(h)
        else:
            a2, h2 = alb, h
        del alb, h
        save_jpg(os.path.join(TEX, "2k", name + ".jpg"), a2, 90)
        if nstr > 0:
            save_jpg(os.path.join(TEX, "normal", name + "_n.jpg"), normal_map(h2, nstr), 95)
        del a2, h2
        gc.collect()
        print("texture %-12s %.0fs" % (name, time.time() - t0), flush=True)


# ------------------------------------------------------------------ audio
SR = 22050
SRH = 44100


def save_wav(name, x, sr=SR, gain=0.9):
    x = np.asarray(x, dtype=np.float64)
    x = np.tanh(x / (np.max(np.abs(x)) + 1e-9) * 1.2) / np.tanh(1.2) * gain
    data = (x * 32767).astype("<i2")
    with wave.open(os.path.join(AUD, name + ".wav"), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(sr)
        w.writeframes(data.tobytes())


def fnoise(n, lo, hi, r, tilt=0.0, sr=SR):
    """Band-limited noise via FFT (periodic => loopable)."""
    spec = np.fft.rfft(r.standard_normal(n))
    f = np.fft.rfftfreq(n, 1.0 / sr)
    mask = ((f >= lo) & (f <= hi)).astype(float)
    shape = np.where(f > 0, (np.maximum(f, 1.0) / 1000.0) ** tilt, 0.0)
    out = np.fft.irfft(spec * mask * shape, n)
    return out / (np.max(np.abs(out)) + 1e-9)


def damped(t, f, decay, phase=0.0):
    return np.sin(2 * np.pi * f * t + phase) * np.exp(-decay * t)


def place(buf, sig, t0, sr=SRH, gain=1.0):
    i = int(t0 * sr)
    end = min(len(buf), i + len(sig))
    if end > i:
        buf[i:end] += sig[: end - i] * gain


def latch_click(r, strength=1.0, sr=SRH):
    n = int(0.09 * sr)
    t = np.arange(n) / sr
    nz = fnoise(n, 1800, 7000, r, sr=sr) * np.exp(-t * 260)
    ring = damped(t, 3100, 220) * 0.6 + damped(t, 1850, 160) * 0.5
    clunk = damped(t, 210, 90) * 0.8
    return (nz * 0.8 + ring + clunk) * strength


def latch(r, strength=1.0, sr=SRH):
    """Bolt retract/extend: two quick clicks."""
    buf = np.zeros(int(0.14 * sr))
    place(buf, latch_click(r, 1.0, sr), 0.0, sr, strength)
    place(buf, latch_click(r, 0.55, sr), 0.024, sr, strength)
    return buf


def wood_thud(r, strength=1.0, sr=SRH):
    n = int(0.55 * sr)
    t = np.arange(n) / sr
    modes = [(88, 16, 1.0), (142, 22, 0.8), (215, 30, 0.6), (330, 42, 0.45), (470, 55, 0.3)]
    s = sum(a * damped(t, f * (1 + 0.01 * r.standard_normal()), d) for f, d, a in modes)
    low = fnoise(n, 30, 700, r, sr=sr) * np.exp(-t * 55) * 1.2
    slap = fnoise(n, 300, 2500, r, sr=sr) * np.exp(-t * 140) * 0.5
    return (s + low + slap) * strength


def creak(r, dur, f0=34.0, f1=70.0, sr=SRH):
    """Stick-slip hinge creak: irregular pulse train through hinge resonances."""
    n = int(dur * sr)
    out = np.zeros(n)
    res = [(820, 30), (1240, 24), (1710, 20)]
    kt = np.arange(int(0.035 * sr)) / sr
    t = 0.0
    while t < dur:
        frac = t / dur
        f = f0 + (f1 - f0) * (0.5 - 0.5 * np.cos(np.pi * frac)) * (0.6 + 0.8 * r.random())
        t += 1.0 / max(f, 15.0) * r.uniform(0.7, 1.3)
        fr, dec = res[int(r.integers(0, 3))]
        amp = r.uniform(0.4, 1.0) * np.sin(np.pi * min(frac, 1.0)) ** 0.8
        place(out, damped(kt, fr * r.uniform(0.95, 1.05), dec * 6.0), t, sr, amp)
    env = np.sin(np.pi * np.arange(n) / n) ** 0.8
    out += fnoise(n, 350, 2600, r, sr=sr) * 0.25 * env
    return out


def make_door_sounds():
    r = np.random.default_rng(77)
    # ---- opening: bolt retracts, hinge creaks, soft knock at the stop
    n = int(1.4 * SRH)
    buf = np.zeros(n)
    place(buf, latch(r, 0.8), 0.0)
    place(buf, creak(r, 0.85), 0.06, gain=0.8)
    m = int(0.9 * SRH)
    sw = fnoise(m, 200, 1200, r, sr=SRH) * np.sin(np.pi * np.arange(m) / m) ** 1.5
    place(buf, sw, 0.08, gain=0.14)
    place(buf, wood_thud(r, 0.2), 1.0)
    save_wav("door_open", buf, SRH, 0.9)
    # ---- closing: swish, light creak, slam at 0.55 s, latch snap, rattle
    buf = np.zeros(int(1.3 * SRH))
    m = int(0.55 * SRH)
    sw = fnoise(m, 150, 1500, r, sr=SRH) * (np.arange(m) / m) ** 2
    place(buf, sw, 0.0, gain=0.35)
    place(buf, creak(r, 0.4, 30, 55), 0.05, gain=0.3)
    place(buf, wood_thud(r, 1.0), 0.55)
    place(buf, latch_click(r, 0.9), 0.565)
    k = int(0.35 * SRH)
    kt = np.arange(k) / SRH
    rattle = fnoise(k, 800, 3000, r, sr=SRH) * np.exp(-kt * 30)
    place(buf, rattle, 0.58, gain=0.18)
    save_wav("door_close", buf, SRH, 0.9)
    # ---- locked: handle rattle
    buf = np.zeros(int(0.5 * SRH))
    place(buf, latch_click(r, 0.8), 0.0)
    place(buf, latch_click(r, 0.6), 0.1)
    place(buf, latch_click(r, 0.45), 0.19)
    place(buf, wood_thud(r, 0.12), 0.0)
    save_wav("locked", buf, SRH, 0.8)
    # ---- unlock: key scrape + bolt
    buf = np.zeros(int(0.8 * SRH))
    m = int(0.28 * SRH)
    scrape = fnoise(m, 1500, 6000, r, sr=SRH) * np.sin(np.pi * np.arange(m) / m)
    place(buf, scrape, 0.0, gain=0.25)
    place(buf, latch(r, 1.0), 0.3)
    kt = np.arange(int(0.4 * SRH)) / SRH
    place(buf, damped(kt, 1320, 9) * 0.25, 0.34)
    save_wav("unlock", buf, SRH, 0.8)
    print("door sounds done", flush=True)


def make_story_sounds():
    r = np.random.default_rng(5)
    # music-box lullaby (loopable, 16 s)
    sr = SR
    notes = {"C5": 523.25, "D5": 587.33, "E5": 659.25, "G5": 783.99, "A5": 880.0, "C6": 1046.5, "G4": 392.0, "A4": 440.0}
    melody = ["E5", "G5", "A5", "G5", "E5", "D5", "C5", "D5",
              "E5", "G5", "A5", "C6", "A5", "G5", "E5", "G5",
              "A5", "G5", "E5", "D5", "C5", "D5", "E5", "D5",
              "C5", "A4", "G4", "A4", "C5", "D5", "C5", "C5"]
    step = 0.5
    n = int(sr * step * len(melody))
    out = np.zeros(n)
    for i, nm in enumerate(melody):
        f = notes[nm]
        m = int(sr * 1.6)
        t = np.arange(m) / sr
        tone = (np.sin(2 * np.pi * f * t) + 0.35 * np.sin(2 * np.pi * f * 2.01 * t) + 0.15 * np.sin(2 * np.pi * f * 3.97 * t)) * np.exp(-t * 3.2)
        a = int(i * step * sr)
        b = min(n, a + m)
        out[a:b] += tone[: b - a] * 0.6
        if a + m > n:   # wrap the tail so the loop is seamless
            out[: a + m - n] += tone[b - a:] * 0.6
    save_wav("lullaby", out, sr, 0.8)
    # monster growl (1.6 s): low formant-ish rumble with irregular amplitude
    n = int(SR * 1.6)
    t = np.arange(n) / SR
    f0 = 52 + 18 * np.sin(2 * np.pi * 3.0 * t) + 10 * fnoise(n, 0.5, 6, r)
    ph = np.cumsum(2 * np.pi * f0 / SR)
    g = sum((1.0 / k) * np.sin(k * ph) for k in range(1, 9))
    g = g * (0.6 + 0.4 * np.abs(fnoise(n, 2, 14, r))) + 0.5 * fnoise(n, 200, 1200, r) * np.abs(fnoise(n, 3, 20, r))
    g *= np.sin(np.pi * t / t[-1]) ** 0.5
    save_wav("growl", np.tanh(g * 1.3), SR, 0.9)
    # jump-scare sting (1.2 s): dissonant cluster + noise hit
    n = int(SR * 1.2)
    t = np.arange(n) / SR
    st = sum(np.sin(2 * np.pi * f * t) for f in (233.1, 246.9, 311.1, 466.2, 622.3)) * np.exp(-t * 2.2)
    st += 1.2 * fnoise(n, 400, 9000, r) * np.exp(-t * 9)
    save_wav("scare", st, SR, 0.95)
    # light switch click, window knock, shop door bell
    n = int(SR * 0.12)
    t = np.arange(n) / SR
    save_wav("switch", fnoise(n, 1500, 8000, r) * np.exp(-t * 90) + 0.7 * np.sin(2 * np.pi * 900 * t) * np.exp(-t * 120), SR, 0.8)
    n = int(SR * 0.9)
    t = np.arange(n) / SR
    k = np.zeros(n)
    for t0 in (0.0, 0.28, 0.5):
        i = int(t0 * SR)
        m = int(0.2 * SR)
        tt = np.arange(m) / SR
        k[i:i + m] += (damped(tt, 110, 38) + 0.5 * damped(tt, 230, 55)) + 0.4 * fnoise(m, 300, 2500, r) * np.exp(-tt * 90)
    save_wav("knock", k, SR, 0.9)
    n = int(SR * 1.8)
    t = np.arange(n) / SR
    bell = (damped(t, 2093, 3.2) + 0.6 * damped(t, 3136, 4.0) + 0.4 * damped(t, 2637, 3.6)) * 0.5
    save_wav("bell", bell, SR, 0.7)
    print("story sounds done", flush=True)


def make_blips():
    """Short voiced syllables (a,e,i,o,u) built from a glottal pulse train + vowel formants.
    The game plays them in rhythm with the subtitles when the phone has no text-to-speech voice."""
    r = np.random.default_rng(9)
    vowels = {"a": (800, 1200, 2600), "e": (500, 1800, 2500), "i": (300, 2300, 3000), "o": (500, 900, 2400), "u": (320, 800, 2300)}
    n = int(SR * 0.12)
    t = np.arange(n) / SR
    for name, (f1, f2, f3) in vowels.items():
        f0 = 135.0
        out = np.zeros(n)
        period = int(SR / f0)
        kt = np.arange(int(0.02 * SR)) / SR
        kernel = damped(kt, f1, 160) + 0.7 * damped(kt, f2, 220) + 0.35 * damped(kt, f3, 300)
        for i in range(0, n - len(kernel), period):
            out[i:i + len(kernel)] += kernel * (1.0 + 0.1 * r.standard_normal())
        env = np.minimum(1.0, t / 0.012) * np.exp(-t * 14.0)
        out = out * env + 0.02 * fnoise(n, 300, 3000, r) * env
        save_wav("blip_" + name, out, SR, 0.8)
    print("blips done", flush=True)


def make_audio():
    r = np.random.default_rng(42)
    make_blips()
    make_story_sounds()
    n = SR * 6
    rain = fnoise(n, 900, 9000, r, tilt=-0.2)
    mod = 0.8 + 0.2 * fnoise(n, 0.2, 12, r)
    save_wav("rain", rain * mod, SR, 0.6)
    n = SR * 12
    wind = fnoise(n, 50, 700, r, tilt=-0.6)
    swell = 0.55 + 0.45 * fnoise(n, 0.05, 0.4, r)
    save_wav("wind", wind * swell, SR, 0.7)
    n = SR * 12
    t = np.arange(n) / SR
    d = (np.sin(2 * np.pi * 55.0 * t) + 0.8 * np.sin(2 * np.pi * 55.25 * t)
         + 0.4 * np.sin(2 * np.pi * 82.5 * t) + 0.25 * np.sin(2 * np.pi * 110.5 * t))
    d *= 0.7 + 0.3 * np.sin(2 * np.pi * (1 / 12.0) * t)
    save_wav("drone", d, SR, 0.5)
    n = SR * 2
    t = np.arange(n) / SR
    e = np.zeros(n)
    for k in range(1, 11):
        e += (1.0 / k ** 0.8) * np.sin(2 * np.pi * 55.0 * k * t + k * 0.7)
    e += 0.2 * fnoise(n, 60, 900, r)
    e *= 1 + 0.15 * np.sin(2 * np.pi * 11.0 * t)
    save_wav("engine", np.tanh(e * 1.4), SR, 0.8)
    n = SR * 6
    t = np.arange(n) / SR
    th = fnoise(n, 25, 320, r, tilt=-0.5)
    env = np.exp(-t / 1.7) * (0.6 + 0.4 * np.abs(fnoise(n, 0.3, 3.0, r)))
    env *= np.clip(t / 0.06, 0, 1)
    crack = fnoise(n, 300, 5000, r) * np.exp(-t / 0.12)
    save_wav("thunder", th * env + 0.5 * crack, SR, 0.95)
    n = int(SR * 0.25)
    t = np.arange(n) / SR
    s = fnoise(n, 90, 1200, r) * np.exp(-t * 28) + 0.6 * np.sin(2 * np.pi * 70 * t) * np.exp(-t * 40)
    save_wav("step", s, SR, 0.8)
    n = int(SR * 0.5)
    t = np.arange(n) / SR
    p = np.sin(2 * np.pi * 988 * t) * np.exp(-t * 9) + np.sin(2 * np.pi * 1480 * t) * np.exp(-t * 7) * (t > 0.07)
    save_wav("pickup", p, SR, 0.7)
    n = int(SR * 0.4)
    t = np.arange(n) / SR
    pr = fnoise(n, 2000, 9000, r) * np.sin(np.pi * t / t[-1]) * (0.5 + 0.5 * np.abs(fnoise(n, 8, 40, r)))
    save_wav("page", pr, SR, 0.5)
    n = int(SR * 1.2)
    t = np.arange(n) / SR
    g = fnoise(n, 150, 1500, r) * (0.6 + 0.4 * np.sin(2 * np.pi * 9 * t)) * np.sin(np.pi * t / t[-1]) ** 0.4
    save_wav("pour", g, SR, 0.7)
    make_door_sounds()
    print("audio done", flush=True)


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("what", choices=["textures", "audio", "all"])
    ap.add_argument("--only", default="")
    ap.add_argument("--size", type=int, default=4096)
    ap.add_argument("--wear", type=float, default=0.2)
    a = ap.parse_args()
    W = a.wear
    only = [s for s in a.only.split(",") if s]
    if a.what in ("textures", "all"):
        make_textures(only, a.size)
    if a.what in ("audio", "all"):
        make_audio()
