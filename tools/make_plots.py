"""Ve anh cho README tu ket qua mo phong GHDL (chay sau sim/run_sim.sh).

    python tools/make_plots.py   ->  docs/img/*.png
"""
import re
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
from scipy import signal

from iir_model import FS, N_TONE, TONES, design, gain

ROOT = Path(__file__).resolve().parents[1]
BUILD, OUT = ROOT / "sim/build", ROOT / "docs/img"
INK, MUTED, GRID = "#191919", "#666666", "#e6e6e6"
NEW, OLD = "#257de0", "#f47230"                       # slot 1 xanh, slot 2 cam

plt.rcParams.update({
    "figure.facecolor": "white", "axes.facecolor": "white", "savefig.facecolor": "white",
    "axes.edgecolor": INK, "axes.labelcolor": INK, "xtick.color": INK, "ytick.color": INK,
    "text.color": INK, "font.size": 10, "axes.titlesize": 11, "axes.titleweight": "bold",
    "axes.spines.top": False, "axes.spines.right": False, "axes.grid": True,
    "grid.color": GRID, "grid.linewidth": 0.8, "lines.linewidth": 2,
    "legend.frameon": False,
})


def load(name):
    d = np.loadtxt(BUILD / name, dtype=int)
    return d[:, 0], d[:, 1]


def segments(x, y):
    """Tach chuoi test thanh tung doan sin (moi doan N_TONE mau)."""
    return {f: (x[i * N_TONE:(i + 1) * N_TONE], y[i * N_TONE:(i + 1) * N_TONE]) for i, f in enumerate(TONES)}


def fig_freq(new, old):
    b, a, _, _ = design()
    f = np.linspace(1, FS / 2, 600)
    _, H = signal.freqz(b, a, f, fs=FS)
    g_new = [gain(*new[t]) for t in TONES]
    g_old = [gain(old[t][0] / 256, old[t][1] / 32768) for t in TONES]   # cu: vao En8, ra En15

    fig, ax = plt.subplots(figsize=(7.2, 3.6), dpi=150)
    ax.plot(f, abs(H), "--", color=MUTED, lw=1.5, label="Lý thuyết (thiết kế)")
    ax.plot(TONES, g_new, "-o", color=NEW, ms=7, mec="white", mew=1.5, label="Lõi mới (mô phỏng VHDL)")
    ax.plot(TONES, g_old, "-s", color=OLD, ms=7, mec="white", mew=1.5, label="Lõi cũ (mô phỏng VHDL)")
    ax.axvline(1000, color=INK, lw=0.8, ls=":")
    ax.annotate("Fc = 1 kHz\n|H| = 0.707", (1000, 0.707), (1350, 0.82), fontsize=9,
                arrowprops=dict(arrowstyle="-", color=INK, lw=0.8))
    ax.annotate("cũ: 0.0675 ở mọi tần số → không lọc", (3000, g_old[TONES.index(3000)]), (2350, 0.2),
                fontsize=9, color=INK, arrowprops=dict(arrowstyle="-", color=INK, lw=0.8))
    ax.set(xlim=(0, FS / 2), ylim=(0, 1.08), xlabel="Tần số (Hz)", ylabel="Độ lợi |H|",
           title="Đáp ứng tần số: lõi cũ và lõi mới")
    ax.legend(loc="upper right")
    fig.tight_layout()
    fig.savefig(OUT / "freq_response.png")
    plt.close(fig)


def fig_time(new, old):
    fig, axs = plt.subplots(1, 2, figsize=(7.2, 3.3), dpi=150, sharey=True)
    for ax, f in zip(axs, (500, 3000)):
        k = np.arange(100, 140)
        t = k / FS * 1000
        ax.plot(t, new[f][0][k] / 32768, "-o", color=MUTED, lw=1, ms=3, label="Vào (từng mẫu)")
        ax.plot(t, new[f][1][k] / 32768, color=NEW, label="Ra, lõi mới")
        ax.plot(t, old[f][1][k] / 32768, color=OLD, label="Ra, lõi cũ")
        ax.set(title=f"Sin {f} Hz" + (" (dưới Fc: đi qua)" if f < 1000 else " (trên Fc: bị chặn)"),
               xlabel="Thời gian (ms)", ylim=(-1.05, 1.05))
    axs[0].set_ylabel("Giá trị thực")
    fig.legend(*axs[0].get_legend_handles_labels(), loc="upper center", ncol=3, fontsize=9)
    fig.tight_layout(rect=(0, 0, 1, 0.9))
    fig.savefig(OUT / "time_domain.png")
    plt.close(fig)


def parse_vcd(path, wanted):
    """Doc VCD toi gian: tra ve {ten: [(t_ps, gia_tri)]} cho cac duong dan trong 'wanted'."""
    ids, scope, data, t = {}, [], {}, 0
    for line in open(path):
        s = line.split()
        if not s:
            continue
        if s[0] == "$scope":
            scope.append(s[2])
        elif s[0] == "$upscope":
            scope.pop()
        elif s[0] == "$var":
            name = "/".join(scope[1:] + [re.sub(r"\[.*", "", s[4])])
            if name in wanted:
                ids[s[3]] = wanted[name]
                data[wanted[name]] = []
        elif s[0].startswith("#"):
            t = int(s[0][1:])
        elif s[0][0] in "01UX" and s[0][1:] in ids:
            data[ids[s[0][1:]]].append((t, int(s[0][0] == "1")))
        elif s[0][0] == "b" and len(s) == 2 and s[1] in ids:
            v = int(s[0][1:], 2) if set(s[0][1:]) <= {"0", "1"} else 0    # U/X -> 0
            data[ids[s[1]]].append((t, v - (1 << 16) if v >= 1 << 15 else v))
    return data


def fig_axi():
    p = "dut/iir_v1_0_s_axi_inst/"
    sig = parse_vcd(BUILD / "axi.vcd", {
        "clk": "clk", "awvalid": "CPU ghi (AWVALID)", p + "s_valid_in": "validIn (xung)",
        p + "u_iir_core/validout": "validOut", p + "s_done": "done (0x0C)",
        "arvalid": "CPU đọc (ARVALID)", p + "s_result": "kết quả (0x08)"})
    rises = [t for t, v in sig["validIn (xung)"] if v == 1]
    T = 10_000_000                                             # 10 ns = 1 chu ky (fs)
    t0, t1 = rises[1] - 6 * T, rises[2] - 2 * T                # mau thu 2 tron ven
    rows = ["clk", "CPU ghi (AWVALID)", "validIn (xung)", "validOut", "done (0x0C)",
            "CPU đọc (ARVALID)", "kết quả (0x08)"]

    def at(trace, tt):
        v = trace[0][1]
        for ti, vi in trace:
            if ti > tt:
                break
            v = vi
        return v

    fig, ax = plt.subplots(figsize=(7.2, 3.4), dpi=150)
    for r, name in enumerate(rows):
        y0 = (len(rows) - 1 - r) * 1.4
        tr = sig[name]
        pts = [t0] + [t for t, _ in tr if t0 < t < t1] + [t1]
        xs = [(t - t0) / T for t in pts]
        if name.startswith("kết quả"):
            for i in range(len(pts) - 1):
                v = at(tr, pts[i])
                x_a, x_b = xs[i], xs[i + 1]
                ax.fill_between([x_a, x_b], y0, y0 + 0.8, color="#e2eeff", lw=0)
                ax.plot([x_a, x_b, x_b, x_a, x_a], [y0, y0, y0 + 0.8, y0 + 0.8, y0], color=INK, lw=1)
                ax.text((x_a + x_b) / 2, y0 + 0.4, str(v), ha="center", va="center", fontsize=8.5)
        else:
            vals = [at(tr, t) for t in pts]
            xx, yy = [], []
            for i in range(len(pts) - 1):
                xx += [xs[i], xs[i + 1]]
                yy += [y0 + 0.8 * vals[i]] * 2
            lw = 1 if name == "clk" else 1.6
            ax.plot(xx, yy, color=INK, lw=lw, drawstyle="default")
            if name != "clk":
                ax.fill_between(xx, y0, yy, color="#fff3b3" if "CPU" in name else "#e3f6e8", lw=0)
        ax.text(-0.6, y0 + 0.4, name, ha="right", va="center", fontsize=8.5)
    v_in = [t for t in rises if t0 < t < t1][0]
    v_out = [t for t, v in sig["validOut"] if v == 1 and t > v_in][0]
    xa, xb = (v_in - t0) / T, (v_out - t0) / T
    ytop = len(rows) * 1.4 - 0.2
    ax.annotate("", (xb, ytop), (xa, ytop), arrowprops=dict(arrowstyle="<->", color=INK, lw=0.9))
    ax.text((xa + xb) / 2, ytop + 0.12, f"{round(xb - xa)} chu kỳ", ha="center", va="bottom", fontsize=8.5)
    ax.set(xlim=(0, (t1 - t0) / T), ylim=(-0.3, ytop + 0.7), yticks=[], xlabel="Chu kỳ clock (100 MHz)",
           title="Mô phỏng AXI: mỗi lần CPU ghi 0x04 là 1 mẫu")
    ax.set_xticks(range(0, int((t1 - t0) / T) + 1, 2))
    ax.grid(axis="y", visible=False)
    ax.spines["left"].set_visible(False)
    fig.tight_layout()
    fig.savefig(OUT / "axi_waveform.png")
    plt.close(fig)


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    new = segments(*load("out_core.txt"))
    old = segments(*load("out_old.txt"))
    fig_freq(new, old)
    fig_time(new, old)
    fig_axi()
    print("f (Hz) | moi   | cu")
    for t in TONES:
        print(f"{t:6d} | {gain(*new[t]):.3f} | {gain(old[t][0] / 256, old[t][1] / 32768):.4f}")


if __name__ == "__main__":
    main()
