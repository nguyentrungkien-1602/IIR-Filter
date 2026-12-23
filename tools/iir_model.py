"""Thiet ke bo loc + mo hinh bit-true cua loi IIR (ip/IIR_1.0/src/iir_core.vhd).

    python tools/iir_model.py

- In he so dang so nguyen (x 2^15) de doi chieu voi iir_core.vhd
- Ghi sim/vectors.txt     : "x y_mong_doi" moi dong (cho tb_iir_core, tb_iir_axi)
- Ghi sim/vectors_legacy.txt : cung tin hieu, thang En8 cho loi cu (legacy)
- In do loi mong doi cho code C (vitis/src/main.c)
"""
import math
from pathlib import Path

import numpy as np
from scipy import signal

FS, FC = 10_000, 1_000
Q = 1 << 15                       # he so va du lieu: 15 bit le
ROOT = Path(__file__).resolve().parents[1]

# Doan tin hieu test: (ten, so mau). Moi doan sin dai 200 mau, bien do 0.9.
TONES = [250, 500, 1000, 1500, 2000, 3000, 4000]
N_TONE = 200


def design():
    b, a = signal.butter(2, FC / (FS / 2))
    sos = signal.tf2sos(b, a)
    g = sos[0, 0]
    return b, a, g, sos[0] / [g, g, g, 1, 1, 1]


def coef_int():
    b, a, g, s = design()
    return dict(G=round(g * Q), B0=round(s[0] * Q), B1=round(s[1] * Q), B2=round(s[2] * Q),
                A1=round(a[1] * Q), A2=round(a[2] * Q))


def round_sat(v, shift, width):
    v = (v + (1 << (shift - 1))) >> shift            # >> cua Python la dich so hoc (floor)
    lo, hi = -(1 << (width - 1)), (1 << (width - 1)) - 1
    return max(lo, min(hi, v))


def iir_bittrue(xs, c=None):
    """Giong het iir_core.vhd tung bit. xs: so nguyen sfix16_En15."""
    c = c or coef_int()
    w1 = w2 = 0
    ys = []
    for x in xs:
        acc_w = ((c["G"] * x) << 8) - c["A1"] * w1 - c["A2"] * w2      # En38
        w0 = round_sat(acc_w, 15, 24)                                   # En23
        acc_y = c["B0"] * w0 + c["B1"] * w1 + c["B2"] * w2              # En38
        ys.append(round_sat(acc_y, 23, 16))                             # En15
        w2, w1 = w1, w0
    return ys


def tone(f, n=N_TONE, amp=0.9, frac=15):
    return [round(amp * (1 << frac) * math.sin(2 * math.pi * f * k / FS)) for k in range(n)]


def stimulus(frac=15):
    """Chuoi test: cac doan sin + buoc nhay + ngau nhien day thang (thu bao hoa)."""
    x = []
    for f in TONES:
        x += tone(f, frac=frac)
    full = (1 << frac) - 1
    x += [full // 2] * 100 + [-(full // 2)] * 100
    rng = np.random.default_rng(1)
    x += [int(v) for v in rng.integers(-full, full, 300)]
    return x


def gain(x, y):
    """Do loi = sqrt(nang luong ra / nang luong vao), bo 100 mau dau (qua do)."""
    x, y = np.asarray(x[100:], float), np.asarray(y[100:], float)
    return math.sqrt((y ** 2).sum() / (x ** 2).sum())


def main():
    b, a, g, s = design()
    c = coef_int()
    print(f"b = {b}\na = {a}\ng = {g:.6f}  sos = {s}")
    print("He so x 2^15 (dan vao iir_core.vhd):")
    for k, v in c.items():
        print(f"  {k:2s} = {v:7d}")

    x = stimulus()
    y = iir_bittrue(x)
    (ROOT / "sim").mkdir(exist_ok=True)
    (ROOT / "sim/vectors.txt").write_text("".join(f"{a_} {b_}\n" for a_, b_ in zip(x, y)))
    (ROOT / "sim/vectors_legacy.txt").write_text("".join(f"{v} 0\n" for v in stimulus(frac=8)))
    print(f"Da ghi sim/vectors.txt ({len(x)} mau)")

    print("\n f (Hz) | |H| ly thuyet | bit-true")
    for f in TONES:
        _, H = signal.freqz(b, a, [f], fs=FS)
        xt = tone(f)
        print(f" {f:6d} | {abs(H[0]):12.4f} | {gain(xt, iir_bittrue(xt)):8.4f}")

    # Gia tri mong doi cho code C: bang sin 20 diem, 200 mau, reset truoc moi tan so
    table = [round(0.9 * 32767 * math.sin(2 * math.pi * k / 20)) for k in range(20)]
    print("\nCode C: sin_table =", table)
    for f in (500, 1000, 3000):
        step = f // 500
        xt = [table[(step * k) % 20] for k in range(200)]
        print(f"  {f} Hz: gain x1000 = {round(1000 * gain(xt, iir_bittrue(xt)))}")


if __name__ == "__main__":
    main()
