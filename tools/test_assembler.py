#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Модульные тесты ассемблера WAM-16 (запуск: python3 -m unittest tools/test_assembler.py)."""

import os
import sys
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tools"))
from assembler import Assembler, AsmError, eval_expr, read_mem_file  # noqa: E402


def asm(src):
    a = Assembler()
    return a.assemble(src), a


class TestEncoding(unittest.TestCase):
    def test_r_type(self):
        self.assertEqual(asm("ADD R4, R2, R3")[0], [0x01423000])
        self.assertEqual(asm("sub r1, r2, r3")[0], [0x02123000])

    def test_i_type_and_negative_imm(self):
        self.assertEqual(asm("ADDI R1, R1, -1")[0], [0x1011FFFF])
        self.assertEqual(asm("ORI R6, R6, 0x100")[0], [0x12660100])

    def test_cmp_formats(self):
        self.assertEqual(asm("CMP R1, R2")[0], [0x09012000])
        self.assertEqual(asm("CMPI R1, 0")[0], [0x16010000])

    def test_memory_operands(self):
        self.assertEqual(asm("LW R1, 0(R0)")[0], [0x20100000])
        self.assertEqual(asm("SW R2, 1(R0)")[0], [0x21200001])
        self.assertEqual(asm("LW R3, 0xFF0A")[0], [0x2030FF0A])      # абсолютный адрес
        self.assertEqual(asm("SW R9, (R11)")[0], [0x219B0000])

    def test_jumps_and_labels(self):
        words, a = asm("start: NOP\nloop: JMP loop\nBEQ start\nCALL loop\nJR R15")
        self.assertEqual(words, [0x00000000, 0x30000001, 0x31000000, 0x37000001, 0x380F0000])

    def test_custom(self):
        self.assertEqual(asm("TIMER_TICK R5")[0], [0x40500000])
        self.assertEqual(asm("RND R8")[0], [0x41800000])
        self.assertEqual(asm("TTICK R1")[0], [0x40100000])

    def test_halt(self):
        self.assertEqual(asm("HALT")[0], [0xFF000000])


class TestPseudo(unittest.TestCase):
    def test_expansions(self):
        words, _ = asm("LI R2, 0\nMOV R2, R3\nDEC R1\nINC R7\nCLR R6\nTST R1\nRET")
        self.assertEqual(words, [0x10200000, 0x01230000, 0x1011FFFF, 0x10770001,
                                 0x05666000, 0x16010000, 0x380F0000])

    def test_push_pop_two_words(self):
        words, a = asm("PUSH R9\nPOP R13\nend: HALT")
        self.assertEqual(len(words), 5)
        self.assertEqual(a.symbols["END"], 4)

    def test_aliases(self):
        self.assertEqual(asm("x: B x\nBZ x\nBNZ x")[0], [0x30000000, 0x31000000, 0x32000000])


class TestDirectivesAndExpressions(unittest.TestCase):
    def test_equ_and_expr(self):
        words, a = asm(".equ BASE, 0xFF00\nROW = 3\nSW R1, BASE + (ROW << 1)")
        self.assertEqual(words, [0x2110FF06])

    def test_data_section(self):
        _, a = asm(".data\ntab: .word 1, 2, 'A'\nbuf: .space 2\nmsg: .ascii \"Hi\"\n.text\nLW R1, tab+2")
        self.assertEqual(a.data_image(), [1, 2, 65, 0, 0, ord("H"), ord("i")])
        self.assertEqual(a.symbols["MSG"], 5)

    def test_org(self):
        _, a = asm(".data\n.org 0x10\nv: .word 7")
        self.assertEqual(a.symbols["V"], 0x10)
        self.assertEqual(a.data_image()[0x10], 7)

    def test_comments(self):
        words, _ = asm("; comment\nNOP // another\n   \nHALT ; end")
        self.assertEqual(words, [0, 0xFF000000])

    def test_eval(self):
        self.assertEqual(eval_expr("~0 & 0xFF", {}), 0xFF)
        self.assertEqual(eval_expr("(1+2)*3 - 'a'", {}), 9 - 97)


class TestErrors(unittest.TestCase):
    def check(self, src, fragment):
        with self.assertRaises(AsmError) as cm:
            asm(src)
        self.assertIn(fragment, str(cm.exception))

    def test_unknown_mnemonic(self):
        self.check("FOO R1", "неизвестная мнемоника")

    def test_bad_register(self):
        self.check("ADD R1, R2, R16", "ожидался регистр")

    def test_undefined_symbol(self):
        self.check("JMP nowhere", "неизвестный символ")

    def test_duplicate_label(self):
        self.check("a: NOP\na: NOP", "повторное определение")

    def test_imm_range(self):
        self.check("ADDI R1, R1, 70000", "не помещается в 16 бит")

    def test_operand_count(self):
        self.check("ADD R1, R2", "ожидается операндов")


class TestCrossVerification(unittest.TestCase):
    def test_sort_matches_manual_machine_code(self):
        with open(os.path.join(ROOT, "sw", "sort.asm"), encoding="utf-8") as f:
            words, _ = asm(f.read())
        ref = read_mem_file(os.path.join(ROOT, "sw", "sort_manual.bin"))
        self.assertEqual(words, ref)

    def test_programs_assemble(self):
        for name in ("isa_test.asm", "wash.asm", "mole.asm"):
            with open(os.path.join(ROOT, "sw", name), encoding="utf-8") as f:
                words, _ = asm(f.read())
            self.assertGreater(len(words), 50)


if __name__ == "__main__":
    unittest.main(verbosity=2)
