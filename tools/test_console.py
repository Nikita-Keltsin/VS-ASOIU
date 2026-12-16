#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
test_console.py — сценарные тесты программ на модели SoC (через мост tb_console.v).
Каждый тест запускает симуляцию, подаёт нажатия клавиш по сценарию и проверяет
выходы периферии кадр за кадром.  Запуск: python3 -m unittest tools/test_console.py
"""
import os
import sys
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tools"))
import run_console as rc  # noqa: E402

FPS = 20
X_MASK = 0x9669
LIFE = [0, 30, 26, 22, 18, 14]
MAXM = [0, 2, 2, 3, 3, 4]
B_START, B_STOP, B_MODE = 1, 2, 4


def bits(x):
    return bin(x).count("1")


class Runner:
    """Обёртка: кадр -> решение (keys, btn) -> следующий кадр."""

    def __init__(self, app):
        self.sim = rc.Sim(app)
        self.fr = self.sim.next_frame()

    def step(self, keys=0, btn=0):
        self.sim.send(keys, btn)
        self.fr = self.sim.next_frame()
        return self.fr

    def run(self, n, policy=None):
        out = []
        for _ in range(n):
            k, b = policy(self.fr) if policy else (0, 0)
            out.append(self.step(k, b))
        return out

    def close(self):
        self.sim.close()


# =============================================================== Whack-a-Mole
class TestMole(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        rc.build("mole")

    def setUp(self):
        self.r = Runner("mole")

    def tearDown(self):
        self.r.close()

    def test_initial_state(self):
        f = self.r.fr
        self.assertEqual((f.score, f.lives, f.level, f.status), (0, 5, 1, 0))

    def test_mole_lifetime_is_exact(self):
        """Неубитый крот горит ровно life_tab[1] = 30 кадров и отнимает 1 жизнь."""
        frames = self.r.run(120)
        first = next(i for i, f in enumerate(frames) if f.led_r)
        cell = frames[first].led_r & -frames[first].led_r
        visible = 0
        for f in frames[first:]:
            if f.led_r & cell:
                visible += 1
            else:
                break
        self.assertEqual(visible, LIFE[1])
        self.assertEqual(frames[first + visible].lives, 4)

    def test_hit_scores_and_flashes(self):
        while not self.r.fr.led_r:
            self.r.step()
        mole = self.r.fr.led_r & -self.r.fr.led_r
        nxt = self.r.step(keys=mole)
        self.assertEqual(nxt.score, 1)
        self.assertTrue(nxt.led_g & mole, "нет зелёной вспышки на месте попадания")
        self.assertFalse(nxt.led_r & mole, "крот не исчез после попадания")
        self.assertEqual(nxt.lives, 5)

    def test_miss_penalty_not_below_zero(self):
        f = self.r.step(keys=0x0001 if not self.r.fr.led_r & 1 else 0x0002)
        self.assertEqual(f.score, 0)
        while not self.r.fr.led_r:
            self.r.step()
        mole = self.r.fr.led_r & -self.r.fr.led_r
        self.assertEqual(self.r.step(keys=mole).score, 1)
        empty = next(1 << i for i in range(16) if not (self.r.fr.led_r >> i) & 1)
        self.assertEqual(self.r.step(keys=empty).score, 0)

    def test_idle_player_game_over_and_restart(self):
        frames = self.r.run(800)
        lives = [f.lives for f in frames]
        self.assertTrue(all(a - b in (0, 1, 2) for a, b in zip(lives, lives[1:])))
        over = next(i for i, f in enumerate(frames) if f.status & 1)
        self.assertEqual(frames[over].lives, 0)
        self.assertTrue(all(f.led_r in (0, X_MASK) for f in frames[over:]))
        self.assertIn(X_MASK, [f.led_r for f in frames[over:]])
        f = self.r.step(btn=B_START)
        f = self.r.step()
        self.assertEqual((f.score, f.lives, f.level, f.status & 1), (0, 5, 1, 0))

    def test_perfect_player_reaches_max_level(self):
        pilot = rc.MolePilot(delay=3)
        frames = self.r.run(2500, pilot)
        self.assertTrue(all(f.lives == 5 for f in frames))
        self.assertEqual(max(f.level for f in frames), 5)
        self.assertGreater(frames[-1].score, 200)

    def test_slow_player_respects_max_moles(self):
        pilot = rc.MolePilot(delay=12)
        frames = self.r.run(1500, pilot)
        for f in frames:
            if not f.status & 1:
                self.assertLessEqual(bits(f.led_r), MAXM[f.level])


# =============================================================== Стиральная машина
class TestWash(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        rc.build("wash")

    def setUp(self):
        self.r = Runner("wash")

    def tearDown(self):
        self.r.close()

    def test_idle_display(self):
        f = self.r.step()
        self.assertEqual((f.seg, f.level, f.leds, f.status), (0x0016, 1, 0x01, 0))

    def test_mode_cycles_programs(self):
        segs = [self.r.step(btn=B_MODE).seg for _ in range(3)]
        levels = [self.r.fr.level]
        self.assertEqual(segs, [0x0027, 0x0043, 0x0016])
        self.assertEqual(levels, [1])

    def run_until_done(self, limit=2000):
        frames = []
        for _ in range(limit):
            frames.append(self.r.step())
            if frames[-1].status & 1:
                return frames
        self.fail("программа не завершилась")

    def test_quick_program_full_cycle(self):
        frames = [self.r.step(btn=B_START)] + self.run_until_done()
        total = len(frames)
        self.assertEqual(total, 16 * FPS)          # ровно 16 секунд по 20 кадров
        # стадии идут по порядку, замок двери включён, длительности 3/6/3/4 с
        stages = [f.leds & 0x0F for f in frames[:-1]]
        order = [s for i, s in enumerate(stages) if i == 0 or s != stages[i - 1]]
        self.assertEqual(order, [1, 2, 4, 8])
        for led, sec in zip([1, 2, 4, 8], [3, 6, 3, 4]):
            self.assertAlmostEqual(stages.count(led), sec * FPS, delta=1)
        self.assertTrue(all(f.leds & 0x20 for f in frames[:-1]))
        self.assertEqual(frames[-1].leds, 0x10)
        self.assertEqual(frames[-1].seg, 0x0000)

    def test_timer_counts_down(self):
        self.r.step(btn=B_START)
        segs = [f.seg for f in self.r.run(FPS + 1)]
        self.assertEqual(segs[0], 0x0016)
        self.assertEqual(segs[-1], 0x0015)

    def test_pause_freezes_time(self):
        self.r.step(btn=B_START)
        self.r.run(50)
        f = self.r.step(btn=B_START)
        self.assertEqual(f.status & 2, 2)
        frozen = f.seg
        paused = self.r.run(60)
        self.assertTrue(all(p.seg == frozen for p in paused))
        self.r.step(btn=B_START)
        frames = self.run_until_done()
        total = 50 + 1 + 60 + 1 + len(frames)
        self.assertAlmostEqual(total, 16 * FPS + 60 + 2, delta=3)

    def test_stop_resets(self):
        self.r.step(btn=B_START)
        self.r.run(100)
        f = self.r.step(btn=B_STOP)
        f = self.r.step()
        self.assertEqual((f.seg, f.leds, f.status), (0x0016, 0x01, 0))

    def test_long_program_bcd_minutes(self):
        self.r.step(btn=B_MODE)
        f = self.r.step(btn=B_MODE)            # «Интенсивная», 43 с
        self.assertEqual(f.seg, 0x0043)
        self.r.step(btn=B_START)
        self.r.run(FPS * 4)
        self.assertEqual(self.r.fr.seg, 0x0039)

    def test_done_then_start_returns_to_idle(self):
        self.r.step(btn=B_START)
        self.run_until_done()
        self.r.step(btn=B_START)
        f = self.r.step()
        self.assertEqual((f.status, f.leds, f.seg), (0, 0x01, 0x0016))


if __name__ == "__main__":
    unittest.main(verbosity=2)
