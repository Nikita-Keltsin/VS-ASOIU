#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
run_console.py — интерактивный мост «клавиатура ПК <-> симулятор Icarus Verilog».

Курсовая работа «Вычислительные средства АСОИУ». Автор: Кельцин Н.М., ИУ5-51Б.

Приложения:
  mole — игра «Whack-a-Mole» (оценка «5», вариант №9)
  wash — утилита «Стиральная машина» (оценка «4», вариант №23)

Что делает:
  1. ассемблирует программу собственным ассемблером (tools/assembler.py);
  2. компилирует RTL + tb/tb_console.v через iverilog;
  3. запускает vvp и пропускает его ANSI-вывод (лицевую панель) в терминал;
  4. после каждого кадра (строка ##SYNC##) выдерживает темп FPS и отправляет
     в stdin симулятора 5 байт: маску клавиатуры 4x4 (4 hex-цифры) и кнопки.

Клавиатура 4x4:  1 2 3 4 / Q W E R / A S D F / Z X C V  (и в русской раскладке)
Кнопки:          ПРОБЕЛ — START, P — STOP, M — MODE.   Выход: Esc или Ctrl+C.

Примеры:
  python3 tools/run_console.py mole                 # играть
  python3 tools/run_console.py mole --theme city    # то же в оформлении «Неон-Сити»
  python3 tools/run_console.py wash                 # стиральная машина
  python3 tools/run_console.py mole --autoplay --fps 0 --frames 6000 --quiet
"""

import argparse
import json
import os
import shutil
import subprocess
import sys
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tools"))
import assembler  # noqa: E402

APPS = {"mole": ("sw/mole.asm", 0), "wash": ("sw/wash.asm", 1)}
KEYPAD = "1234qwerasdfzxcv"
KEYPAD_RU = "1234йцукфываячсм"                # те же физические клавиши в русской раскладке
B_START, B_STOP, B_MODE = 1, 2, 4
THEMES = {"classic": 0, "city": 1}             # оформление панели (только для игры)


def vvp_name(app, theme="classic"):
    return f"build/tb_{app}.vvp" if theme == "classic" else f"build/tb_{app}_{theme}.vvp"


# ---------------------------------------------------------------------------
# Сборка
# ---------------------------------------------------------------------------
def build(app, theme="classic"):
    asm_src, app_id = APPS[app]
    os.makedirs(os.path.join(ROOT, "build"), exist_ok=True)
    base = os.path.join(ROOT, "build", app)
    asm = assembler.Assembler()
    with open(os.path.join(ROOT, asm_src), encoding="utf-8") as f:
        asm.assemble(f.read())
    asm.write_outputs(base, asm_src)
    if not shutil.which("iverilog"):
        sys.exit("Не найден iverilog. Установите: brew install icarus-verilog "
                 "(macOS) или sudo apt install iverilog (Linux).")
    rtl = sorted(os.path.join("rtl", f) for f in os.listdir(os.path.join(ROOT, "rtl"))
                 if f.endswith(".v"))
    cmd = ["iverilog", "-g2005", "-I", "rtl", "-o", vvp_name(app, theme),
           "-P", f'tb_console.ROM_FILE="build/{app}.hex"',
           "-P", f'tb_console.RAM_FILE="build/{app}_data.hex"',
           "-P", f"tb_console.APP={app_id}",
           "-P", f"tb_console.THEME={THEMES[theme]}",
           "tb/tb_console.v"] + rtl
    subprocess.run(cmd, cwd=ROOT, check=True)


# ---------------------------------------------------------------------------
# Симулятор как объект (используется и для игры, и для сценарных тестов)
# ---------------------------------------------------------------------------
class Frame:
    FIELDS = ("led_r", "led_g", "leds", "seg", "score", "status", "level", "lives", "cycles")

    def __init__(self, n, meta, screen):
        self.n = n
        self.screen = screen
        vals = meta.split()[1:]
        self.led_r, self.led_g, self.leds, self.seg = (int(v, 16) for v in vals[:4])
        self.score, self.status, self.level, self.lives, self.cycles = map(int, vals[4:9])

    def as_dict(self):
        d = {k: getattr(self, k) for k in self.FIELDS}
        d["frame"] = self.n
        return d


class Sim:
    def __init__(self, app, vcd=False, theme="classic"):
        self.proc = subprocess.Popen(
            [shutil.which("vvp") or "vvp", "-n", vvp_name(app, theme)] + (["+vcd"] if vcd else []),
            cwd=ROOT, stdin=subprocess.PIPE, stdout=subprocess.PIPE, bufsize=0)
        self.buf = b""
        self.n = 0

    def next_frame(self):
        while True:
            i = self.buf.find(b"##SYNC##")
            if i >= 0 and self.buf.find(b"\n", i) >= 0:
                break
            chunk = os.read(self.proc.stdout.fileno(), 65536)
            if not chunk:
                return None
            self.buf += chunk
        j = self.buf.find(b"\n", i)
        screen, meta, self.buf = self.buf[:i], self.buf[i:j].decode(), self.buf[j + 1:]
        self.n += 1
        return Frame(self.n, meta, screen)

    def send(self, keys=0, btn=0):
        self.proc.stdin.write(f"{keys & 0xFFFF:04X}".encode() + bytes([0x40 | (btn & 7)]))
        self.proc.stdin.flush()

    def close(self):
        try:
            self.proc.stdin.write(b"Q")
            self.proc.stdin.flush()
        except (BrokenPipeError, ValueError):
            pass
        try:
            return self.proc.communicate(timeout=5)[0] or b""
        except Exception:
            self.proc.kill()
            return b""


# ---------------------------------------------------------------------------
# Неблокирующее чтение клавиатуры
# ---------------------------------------------------------------------------
class Keyboard:
    def __init__(self):
        self.enabled = sys.stdin.isatty()
        self.win = os.name == "nt"
        self.old = None

    def __enter__(self):
        if self.enabled and not self.win:
            import termios
            import tty
            self.fd = sys.stdin.fileno()
            self.old = termios.tcgetattr(self.fd)
            tty.setcbreak(self.fd)
        return self

    def __exit__(self, *exc):
        if self.old is not None:
            import termios
            termios.tcsetattr(self.fd, termios.TCSADRAIN, self.old)
        sys.stdout.write("\033[?25h")
        sys.stdout.flush()

    def _read(self):
        if not self.enabled:
            return ""
        if self.win:
            import msvcrt
            s = ""
            while msvcrt.kbhit():
                s += msvcrt.getwch()
            return s
        import select
        data = b""
        while select.select([sys.stdin], [], [], 0)[0]:
            chunk = os.read(self.fd, 256)
            if not chunk:
                break
            data += chunk
        return data.decode("utf-8", "ignore")

    def poll(self):
        """Возвращает (маска клавиатуры 4x4, маска кнопок, выход?)."""
        s = self._read()
        keys = btn = 0
        quit_ = False
        i = 0
        while i < len(s):
            ch = s[i]
            if ch == "\x1b":
                if i + 1 < len(s) and s[i + 1] in "[O":   # стрелки и т.п. — игнорируем
                    i += 3
                    continue
                quit_ = True
            low = ch.lower()
            if low in KEYPAD:
                keys |= 1 << KEYPAD.index(low)
            elif low in KEYPAD_RU:
                keys |= 1 << KEYPAD_RU.index(low)
            elif ch == " ":
                btn |= B_START
            elif low in "pз":
                btn |= B_STOP
            elif low in "mь":
                btn |= B_MODE
            i += 1
        return keys, btn, quit_


# ---------------------------------------------------------------------------
# Автопилоты
# ---------------------------------------------------------------------------
class MolePilot:
    """Бьёт кротов, видимых не менее `delay` кадров (имитация реакции игрока)."""

    def __init__(self, delay=3, restart_after=20):
        self.delay, self.restart_after = delay, restart_after
        self.seen = {}
        self.over = 0

    def __call__(self, fr):
        if fr.status & 1:
            self.over += 1
            if self.over > self.restart_after:
                self.over = 0
                self.seen.clear()
                return 0, B_START
            return 0, 0
        keys = 0
        for i in range(16):
            if fr.led_r >> i & 1:
                self.seen[i] = self.seen.get(i, 0) + 1
                if self.seen[i] >= self.delay:
                    keys |= 1 << i
            else:
                self.seen.pop(i, None)
        return keys, 0


class WashPilot:
    """Запускает программу, по окончании выбирает следующую и запускает снова."""

    def __init__(self):
        self.t = 0

    def __call__(self, fr):
        self.t += 1
        if fr.status & 1:                      # готово -> ожидание
            self.t = 0
            return 0, B_START
        if not fr.leds & 0x20 and self.t == 5:
            return 0, B_MODE
        if not fr.leds & 0x20 and self.t == 10:
            return 0, B_START
        return 0, 0


# ---------------------------------------------------------------------------
def main():
    ap = argparse.ArgumentParser(description="Интерактивный запуск программ консоли WAM-16")
    ap.add_argument("app", choices=APPS, nargs="?", default="mole")
    ap.add_argument("--fps", type=float, default=20.0, help="кадров в секунду (по умолчанию 20)")
    ap.add_argument("--no-build", action="store_true", help="не пересобирать")
    ap.add_argument("--autoplay", action="store_true", help="управляет автопилот")
    ap.add_argument("--frames", type=int, default=0, help="остановиться после N кадров")
    ap.add_argument("--quiet", action="store_true", help="не выводить панель")
    ap.add_argument("--record", metavar="FILE", help="записать кадры в JSON Lines")
    ap.add_argument("--vcd", action="store_true", help="сохранить build/tb_console.vcd")
    ap.add_argument("--theme", choices=THEMES, default="classic",
                    help="оформление игры: classic или city («Неон-Сити», нужен терминал с 256 цветами)")
    args = ap.parse_args()

    if not args.no_build:
        build(args.app, args.theme)

    sim = Sim(args.app, vcd=args.vcd, theme=args.theme)
    rec = open(args.record, "w", encoding="utf-8") if args.record else None
    pilot = (MolePilot() if args.app == "mole" else WashPilot()) if args.autoplay else None
    out = sys.stdout.buffer
    period = 1.0 / args.fps if args.fps > 0 else 0.0
    frames, max_score, games, last_status = 0, 0, 0, 0
    t0 = time.monotonic()
    deadline = t0

    with Keyboard() as kb:
        if not kb.enabled and not pilot:
            print("stdin не является терминалом — включаю автопилот", file=sys.stderr)
            pilot = MolePilot() if args.app == "mole" else WashPilot()
        try:
            while True:
                fr = sim.next_frame()
                if fr is None:
                    break
                frames += 1
                if not args.quiet:
                    out.write(fr.screen)
                    out.flush()
                max_score = max(max_score, fr.score)
                if fr.status & 1 and not last_status & 1:
                    games += 1
                last_status = fr.status
                if rec:
                    rec.write(json.dumps(fr.as_dict()) + "\n")
                if period:
                    deadline += period
                    delay = deadline - time.monotonic()
                    if delay > 0:
                        time.sleep(delay)
                    else:
                        deadline = time.monotonic()
                keys, btn, quit_ = kb.poll()
                if pilot:
                    k2, b2 = pilot(fr)
                    keys, btn = keys | k2, btn | b2
                if quit_ or (args.frames and frames >= args.frames):
                    break
                sim.send(keys, btn)
        except (BrokenPipeError, KeyboardInterrupt):
            pass
        finally:
            rest = sim.close()
            if not args.quiet:
                out.write(rest)
                out.flush()
            if rec:
                rec.close()

    dt = time.monotonic() - t0
    what = "завершённых игр" if args.app == "mole" else "завершённых стирок"
    print(f"\nКадров: {frames}, {what}: {games}, лучший счёт: {max_score}, "
          f"время: {dt:.1f} с, средний FPS: {frames / dt if dt else 0:.1f}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
