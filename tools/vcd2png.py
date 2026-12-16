#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
vcd2png.py — построение временных диаграмм из VCD-файла (для отчёта).
Рисует выбранные сигналы в стиле логического анализатора (как GTKWave).

Пример:
  python3 tools/vcd2png.py build/tb_fib.vcd out.png --from 30 --to 330 \
      -s tb_fib.clk -s tb_fib.PC:hex -s tb_fib.STATE:state
"""
import argparse
import re

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402

WIDTHS = {}
STATE_NAMES = {0: "FETCH", 1: "DEC", 2: "EXEC", 3: "MEM", 4: "WB", 5: "HALT"}


def add(changes, t, v):
    """Несколько изменений в одну метку времени (дельта-циклы) — берём последнее."""
    if changes and changes[-1][0] == t:
        changes[-1] = (t, v)
    else:
        changes.append((t, v))
    if len(changes) >= 2 and changes[-2][1] == changes[-1][1]:
        changes.pop()                       # значение фактически не изменилось


def parse_vcd(path, wanted):
    """Возвращает {полное_имя: [(t, value_str)]} для запрошенных сигналов."""
    ids, scope, data = {}, [], {}
    timescale_ps = 1
    with open(path, encoding="utf-8", errors="replace") as f:
        header = True
        t = 0
        for line in f:
            line = line.strip()
            if header:
                if line.startswith("$scope"):
                    scope.append(line.split()[2])
                elif line.startswith("$upscope"):
                    scope.pop()
                elif line.startswith("$var"):
                    p = line.split()
                    name = ".".join(scope + [p[4]])
                    if name in wanted:
                        ids.setdefault(p[3], []).append(name)
                        WIDTHS[name] = int(p[2])
                        data[name] = []
                elif line.startswith("$timescale"):
                    m = re.search(r"(\d+)\s*(s|ms|us|ns|ps)", line + next(f, ""))
                    if m:
                        timescale_ps = int(m.group(1)) * {"s": 10**12, "ms": 10**9, "us": 10**6,
                                                           "ns": 1000, "ps": 1}[m.group(2)]
                elif line.startswith("$enddefinitions"):
                    header = False
                continue
            if not line:
                continue
            c = line[0]
            if c == "#":
                t = int(line[1:]) * timescale_ps
            elif c in "bBrR":
                parts = line[1:].split()
                if len(parts) != 2:
                    continue
                val, ident = parts
                for n in ids.get(ident, []):
                    add(data[n], t, val)
            elif c in "01xXzZ":
                for n in ids.get(line[1:], []):
                    add(data[n], t, c)
    return data


def fmt_value(v, mode):
    if any(ch in v.lower() for ch in "xz"):
        return "x"
    n = int(v, 2)
    if mode == "state":
        return STATE_NAMES.get(n, str(n))
    if mode == "dec":
        return str(n)
    if mode == "sdec":
        w = len(v)
        return str(n - (1 << 16) if n >= 1 << 15 and w > 15 else n)
    if mode.startswith("bin"):
        return format(n, "0%sb" % (mode[3:] or "1"))
    return format(n, "X")


def value_at(changes, t):
    v = changes[0][1] if changes else "x"
    for tc, val in changes:
        if tc <= t:
            v = val
        else:
            break
    return v


def plot(vcd, out, signals, t0_ns, t1_ns, title=None, width=11.0):
    names = [s.split(":")[0] for s in signals]
    modes = [s.split(":")[1] if ":" in s else "auto" for s in signals]
    data = parse_vcd(vcd, set(names))
    t0, t1 = t0_ns * 1000, t1_ns * 1000
    h = 0.42 * len(signals) + 0.7
    fig, ax = plt.subplots(figsize=(width, h), dpi=200)
    ax.set_xlim(t0_ns, t1_ns)
    ax.set_ylim(-0.6, len(signals) - 0.2)
    ax.invert_yaxis()
    ax.set_yticks(range(len(signals)))
    ax.set_yticklabels([n.split(".")[-1] for n in names], fontsize=8, family="DejaVu Sans Mono")
    ax.tick_params(axis="x", labelsize=7)
    ax.set_xlabel("время, нс", fontsize=8)
    ax.grid(axis="x", color="#dddddd", linewidth=0.5)
    for spine in ("top", "right"):
        ax.spines[spine].set_visible(False)

    for row, (name, mode) in enumerate(zip(names, modes)):
        ch = data.get(name, [])
        if not ch:
            raise SystemExit(f"сигнал {name} не найден в {vcd}")
        width_bits = WIDTHS.get(name, max(len(v) for _, v in ch))
        pts = [(t0, value_at(ch, t0))] + [(t, v) for t, v in ch if t0 < t < t1] + [(t1, None)]
        y_hi, y_lo = row - 0.3, row + 0.3
        if width_bits == 1 and mode == "auto":
            for (ta, va), (tb, _) in zip(pts, pts[1:]):
                y = y_hi if va == "1" else y_lo
                ax.plot([ta / 1000, tb / 1000], [y, y], color="black", linewidth=0.9)
            for (ta, va), (tb, vb) in zip(pts, pts[1:-1] + [(t1, None)]):
                pass
            for i in range(1, len(pts) - 1):
                ax.plot([pts[i][0] / 1000] * 2, [y_hi, y_lo], color="black", linewidth=0.9)
        else:
            if mode == "auto":
                mode = "hex"
            # объединяем одинаковые соседние значения
            merged = [pts[0]]
            for p in pts[1:-1]:
                if fmt_value(p[1], mode) != fmt_value(merged[-1][1], mode):
                    merged.append(p)
            merged.append(pts[-1])
            for (ta, va), (tb, _) in zip(merged, merged[1:]):
                xa, xb = ta / 1000, tb / 1000
                d = min(0.25 * (t1_ns - t0_ns) / 200, (xb - xa) / 3)
                ax.fill([xa, xa + d, xb - d, xb, xb - d, xa + d],
                        [row, y_hi, y_hi, row, y_lo, y_lo],
                        facecolor="#eef3fb", edgecolor="black", linewidth=0.7)
                label = fmt_value(va, mode)
                span = xb - xa
                if span > (t1_ns - t0_ns) * 0.012 * max(2, len(label)) / 2.2:
                    ax.text((xa + xb) / 2, row, label, ha="center", va="center",
                            fontsize=6.5, family="DejaVu Sans Mono")
    if title:
        ax.set_title(title, fontsize=9)
    fig.tight_layout()
    fig.savefig(out)
    plt.close(fig)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("vcd")
    ap.add_argument("out")
    ap.add_argument("-s", "--signal", action="append", required=True,
                    help="полное_имя[:hex|dec|sdec|state|binN]")
    ap.add_argument("--from", dest="t0", type=float, default=0, help="начало, нс")
    ap.add_argument("--to", dest="t1", type=float, required=True, help="конец, нс")
    ap.add_argument("--title")
    ap.add_argument("--width", type=float, default=11.0)
    a = ap.parse_args()
    plot(a.vcd, a.out, a.signal, a.t0, a.t1, a.title, a.width)


if __name__ == "__main__":
    main()
