#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
assembler.py — двухпроходный ассемблер для процессора WAM-16.

Курсовая работа «Вычислительные средства АСОИУ», вариант «Whack-a-Mole».
Автор: Кельцин Н.М., ИУ5-51Б.

Возможности:
  * метки (`label:`), комментарии (`;` и `//`), пустые строки, любой регистр букв;
  * секции `.text` (ROM, слова 32 бита) и `.data` (RAM, слова 16 бит);
  * директивы `.org`, `.equ NAME, expr` (или `NAME = expr`), `.word`, `.space`, `.ascii`;
  * арифметические выражения: + - * / % << >> & | ^ ~, скобки, 0x.., 0b.., 'A',
    имена меток и констант (например, `obs+7`, `VRAM + (ROW << 1)`);
  * псевдоинструкции: LI, MOV, INC, DEC, CLR, NEG, TST, B, BZ, BNZ, RET, PUSH, POP;
  * выходные файлы: .hex ($readmemh), .bin ($readmemb), _data.hex (RAM), .lst (листинг);
  * режим сверки `--compare` с эталонным машинным кодом (cross-verification).

Использование:
  python3 tools/assembler.py sw/mole.asm -o build/mole
  python3 tools/assembler.py sw/sort.asm -o build/sort --compare sw/sort_manual.bin
"""

import argparse
import ast
import operator
import os
import re
import sys

# ---------------------------------------------------------------------------
# Описание системы команд
# ---------------------------------------------------------------------------
# Форматы операндов:
#   N   — без операндов              (NOP, HALT)
#   RRR — rd, rs, rt                 (ADD, SUB, ...)
#   RR  — rd, rs                     (NOT)
#   C   — rs, rt                     (CMP)
#   RRI — rd, rs, imm                (ADDI, ...)
#   CI  — rs, imm                    (CMPI)
#   M   — rd, imm(rs)                (LW, SW)
#   J   — addr                       (JMP, Bxx, CALL)
#   JR  — rs                         (JR)
#   R   — rd                         (TIMER_TICK, RND)
INSTRUCTIONS = {
    "NOP":  (0x00, "N"),
    "ADD":  (0x01, "RRR"), "SUB":  (0x02, "RRR"), "AND": (0x03, "RRR"),
    "OR":   (0x04, "RRR"), "XOR":  (0x05, "RRR"), "NOT": (0x06, "RR"),
    "SHL":  (0x07, "RRR"), "SHR":  (0x08, "RRR"), "CMP": (0x09, "C"),
    "ADDI": (0x10, "RRI"), "ANDI": (0x11, "RRI"), "ORI": (0x12, "RRI"),
    "XORI": (0x13, "RRI"), "SHLI": (0x14, "RRI"), "SHRI": (0x15, "RRI"),
    "CMPI": (0x16, "CI"),
    "LW":   (0x20, "M"),   "SW":   (0x21, "M"),
    "JMP":  (0x30, "J"),   "BEQ":  (0x31, "J"),   "BNE": (0x32, "J"),
    "BLT":  (0x33, "J"),   "BGE":  (0x34, "J"),   "BLTU": (0x35, "J"),
    "BGEU": (0x36, "J"),   "CALL": (0x37, "J"),   "JR":  (0x38, "JR"),
    "TIMER_TICK": (0x40, "R"),
    "RND":  (0x41, "R"),
    "HALT": (0xFF, "N"),
}

# Синонимы мнемоник
ALIASES = {"TTICK": "TIMER_TICK", "B": "JMP", "BZ": "BEQ", "BNZ": "BNE"}

# Псевдоинструкции: имя -> (число машинных слов, функция раскрытия)
#   функция получает список строк-операндов, возвращает список (мнемоника, операнды)
PSEUDO = {
    "LI":   (1, lambda o: [("ADDI", [o[0], "R0", o[1]])]),
    "MOV":  (1, lambda o: [("ADD",  [o[0], o[1], "R0"])]),
    "INC":  (1, lambda o: [("ADDI", [o[0], o[0], "1"])]),
    "DEC":  (1, lambda o: [("ADDI", [o[0], o[0], "0xFFFF"])]),
    "CLR":  (1, lambda o: [("XOR",  [o[0], o[0], o[0]])]),
    "NEG":  (1, lambda o: [("SUB",  [o[0], "R0", o[1]])]),
    "TST":  (1, lambda o: [("CMPI", [o[0], "0"])]),
    "RET":  (1, lambda o: [("JR",   ["R15"])]),
    "PUSH": (2, lambda o: [("ADDI", ["SP", "SP", "0xFFFF"]), ("SW", [o[0], "0(SP)"])]),
    "POP":  (2, lambda o: [("LW",   [o[0], "0(SP)"]), ("ADDI", ["SP", "SP", "1"])]),
}
PSEUDO_ARGC = {"LI": 2, "MOV": 2, "INC": 1, "DEC": 1, "CLR": 1, "NEG": 2,
               "TST": 1, "RET": 0, "PUSH": 1, "POP": 1}

FORMAT_ARGC = {"N": 0, "RRR": 3, "RR": 2, "C": 2, "RRI": 3, "CI": 2,
               "M": 2, "J": 1, "JR": 1, "R": 1}

REG_ALIASES = {"ZERO": 0, "SP": 14, "LR": 15}

ROM_WORDS = 512        # размер памяти команд (слов по 32 бита)
RAM_WORDS = 256        # размер памяти данных (слов по 16 бит)


class AsmError(Exception):
    """Ошибка ассемблирования с привязкой к строке исходного файла."""

    def __init__(self, line_no, msg, text=""):
        self.line_no = line_no
        self.msg = msg
        self.text = text
        super().__init__(f"строка {line_no}: {msg}" + (f"\n    > {text}" if text else ""))


# ---------------------------------------------------------------------------
# Вычисление выражений (безопасный разбор через AST, без eval)
# ---------------------------------------------------------------------------
_BINOPS = {
    ast.Add: operator.add, ast.Sub: operator.sub, ast.Mult: operator.mul,
    ast.Div: operator.floordiv, ast.FloorDiv: operator.floordiv, ast.Mod: operator.mod,
    ast.LShift: operator.lshift, ast.RShift: operator.rshift,
    ast.BitAnd: operator.and_, ast.BitOr: operator.or_, ast.BitXor: operator.xor,
}
_UNOPS = {ast.USub: operator.neg, ast.UAdd: operator.pos, ast.Invert: operator.invert}
_CHAR_RE = re.compile(r"'(\\?.)'")


def eval_expr(text, symbols):
    """Вычисляет целочисленное выражение; symbols — словарь имя -> значение."""
    src = text.strip()
    if not src:
        raise ValueError("пустое выражение")

    def char_repl(m):
        ch = m.group(1)
        esc = {"\\n": 10, "\\t": 9, "\\0": 0, "\\\\": 92, "\\'": 39}
        return str(esc[ch]) if ch in esc else str(ord(ch[-1]))

    src = _CHAR_RE.sub(char_repl, src)
    try:
        tree = ast.parse(src, mode="eval")
    except SyntaxError:
        raise ValueError(f"синтаксическая ошибка в выражении «{text.strip()}»")

    def walk(node):
        if isinstance(node, ast.Expression):
            return walk(node.body)
        if isinstance(node, ast.Constant) and isinstance(node.value, int):
            return node.value
        if isinstance(node, ast.BinOp) and type(node.op) in _BINOPS:
            return _BINOPS[type(node.op)](walk(node.left), walk(node.right))
        if isinstance(node, ast.UnaryOp) and type(node.op) in _UNOPS:
            return _UNOPS[type(node.op)](walk(node.operand))
        if isinstance(node, ast.Name):
            key = node.id.upper()
            if key in symbols:
                return symbols[key]
            raise ValueError(f"неизвестный символ «{node.id}»")
        raise ValueError(f"недопустимая конструкция в выражении «{text.strip()}»")

    return walk(tree)


# ---------------------------------------------------------------------------
# Разбор строки исходного текста
# ---------------------------------------------------------------------------
_LABEL_RE = re.compile(r"^([A-Za-z_][A-Za-z0-9_]*)\s*:")
_EQU_RE = re.compile(r"^([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.+)$")
_MEM_RE = re.compile(r"^(.*)\(\s*([A-Za-z0-9_]+)\s*\)\s*$")


def strip_comment(line):
    """Удаляет комментарии `;` и `//`, не трогая символьные литералы."""
    out, in_str, quote = [], False, ""
    i = 0
    while i < len(line):
        ch = line[i]
        if in_str:
            out.append(ch)
            if ch == "\\" and i + 1 < len(line):
                out.append(line[i + 1])
                i += 1
            elif ch == quote:
                in_str = False
        elif ch in "'\"":
            in_str, quote = True, ch
            out.append(ch)
        elif ch == ";" or line.startswith("//", i):
            break
        else:
            out.append(ch)
        i += 1
    return "".join(out).strip()


def split_operands(text):
    """Делит строку операндов по запятым верхнего уровня (вне скобок и кавычек)."""
    ops, depth, cur, in_str, quote = [], 0, [], False, ""
    for ch in text:
        if in_str:
            cur.append(ch)
            if ch == quote:
                in_str = False
            continue
        if ch in "'\"":
            in_str, quote = True, ch
        elif ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
        elif ch == "," and depth == 0:
            ops.append("".join(cur).strip())
            cur = []
            continue
        cur.append(ch)
    tail = "".join(cur).strip()
    if tail:
        ops.append(tail)
    return ops


def parse_reg(tok, line_no, text):
    t = tok.strip().upper()
    if t in REG_ALIASES:
        return REG_ALIASES[t]
    m = re.fullmatch(r"R(\d{1,2})", t)
    if m and int(m.group(1)) < 16:
        return int(m.group(1))
    raise AsmError(line_no, f"ожидался регистр R0..R15, получено «{tok.strip()}»", text)


class Statement:
    """Одна машинная команда (после раскрытия псевдоинструкций)."""

    def __init__(self, line_no, text, mnemonic, operands, addr):
        self.line_no = line_no
        self.text = text
        self.mnemonic = mnemonic
        self.operands = operands
        self.addr = addr
        self.word = None


class Assembler:
    def __init__(self):
        self.symbols = {}
        self.text_stmts = []          # команды для ROM
        self.data = {}                # адрес RAM -> (значение-выражение, line_no, text)
        self.data_listing = []

    # ------------------------------------------------------------------ pass 1
    def pass1(self, lines):
        section = "text"
        pc = {"text": 0, "data": 0}
        pending_data = []             # (addr, expr, line_no, text)

        for line_no, raw in enumerate(lines, 1):
            line = strip_comment(raw)
            if not line:
                continue

            # метки (возможно несколько подряд)
            while True:
                m = _LABEL_RE.match(line)
                if not m:
                    break
                name = m.group(1).upper()
                if name in self.symbols:
                    raise AsmError(line_no, f"повторное определение метки «{m.group(1)}»", raw.strip())
                if name in INSTRUCTIONS or name in PSEUDO or name in ALIASES:
                    raise AsmError(line_no, f"имя метки «{m.group(1)}» совпадает с мнемоникой", raw.strip())
                self.symbols[name] = pc[section]
                line = line[m.end():].strip()
            if not line:
                continue

            # NAME = expr
            m = _EQU_RE.match(line)
            if m and not line.startswith("."):
                self._define(m.group(1), m.group(2), line_no, raw)
                continue

            parts = line.split(None, 1)
            head = parts[0].upper()
            rest = parts[1] if len(parts) > 1 else ""

            # директивы
            if head.startswith("."):
                if head == ".TEXT":
                    section = "text"
                elif head == ".DATA":
                    section = "data"
                elif head == ".ORG":
                    pc[section] = self._eval(rest, line_no, raw)
                elif head in (".EQU", ".SET"):
                    ops = split_operands(rest)
                    if len(ops) != 2:
                        raise AsmError(line_no, ".equ требует 2 операнда: NAME, expr", raw.strip())
                    self._define(ops[0], ops[1], line_no, raw)
                elif head == ".WORD":
                    if section != "data":
                        raise AsmError(line_no, ".word допустима только в секции .data", raw.strip())
                    for expr in split_operands(rest):
                        pending_data.append((pc["data"], expr, line_no, raw.strip()))
                        pc["data"] += 1
                elif head == ".SPACE":
                    if section != "data":
                        raise AsmError(line_no, ".space допустима только в секции .data", raw.strip())
                    n = self._eval(rest, line_no, raw)
                    for _ in range(n):
                        pending_data.append((pc["data"], "0", line_no, raw.strip()))
                        pc["data"] += 1
                elif head in (".ASCII", ".ASCIIZ"):
                    m2 = re.fullmatch(r'\s*"(.*)"\s*', rest)
                    if section != "data" or not m2:
                        raise AsmError(line_no, '.ascii "строка" допустима только в .data', raw.strip())
                    s = bytes(m2.group(1), "utf-8").decode("unicode_escape")
                    if head == ".ASCIIZ":
                        s += "\0"
                    for ch in s:
                        pending_data.append((pc["data"], str(ord(ch)), line_no, raw.strip()))
                        pc["data"] += 1
                else:
                    raise AsmError(line_no, f"неизвестная директива {parts[0]}", raw.strip())
                continue

            # команды
            if section != "text":
                raise AsmError(line_no, "команды допустимы только в секции .text", raw.strip())
            mnem = ALIASES.get(head, head)
            operands = split_operands(rest)
            if mnem in PSEUDO:
                size, expand = PSEUDO[mnem]
                if len(operands) != PSEUDO_ARGC[mnem]:
                    raise AsmError(line_no, f"{mnem}: ожидается операндов: {PSEUDO_ARGC[mnem]}", raw.strip())
                for real, ops in expand(operands):
                    self.text_stmts.append(Statement(line_no, raw.strip(), real, ops, pc["text"]))
                    pc["text"] += 1
            elif mnem in INSTRUCTIONS:
                self.text_stmts.append(Statement(line_no, raw.strip(), mnem, operands, pc["text"]))
                pc["text"] += 1
            else:
                raise AsmError(line_no, f"неизвестная мнемоника «{parts[0]}»", raw.strip())

        if pc["text"] > ROM_WORDS:
            raise AsmError(0, f"программа ({pc['text']} слов) не помещается в ROM ({ROM_WORDS})")
        if pc["data"] > RAM_WORDS:
            raise AsmError(0, f"данные ({pc['data']} слов) не помещаются в RAM ({RAM_WORDS})")
        self.pending_data = pending_data

    def _define(self, name, expr, line_no, raw):
        key = name.strip().upper()
        if key in self.symbols:
            raise AsmError(line_no, f"повторное определение «{name.strip()}»", raw.strip())
        self.symbols[key] = self._eval(expr, line_no, raw)

    def _eval(self, expr, line_no, raw):
        try:
            return eval_expr(expr, self.symbols)
        except ValueError as e:
            raise AsmError(line_no, str(e), raw.strip())

    # ------------------------------------------------------------------ pass 2
    def pass2(self):
        for st in self.text_stmts:
            st.word = self.encode(st)
        self.data = {}
        for addr, expr, line_no, text in self.pending_data:
            val = self._eval(expr, line_no, text)
            self._check_imm(val, line_no, text)
            if addr in self.data:
                raise AsmError(line_no, f"перекрытие данных по адресу 0x{addr:02X}", text)
            self.data[addr] = (val & 0xFFFF, line_no, text)

    def _check_imm(self, val, line_no, text):
        if not -0x8000 <= val <= 0xFFFF:
            raise AsmError(line_no, f"значение {val} не помещается в 16 бит", text)

    def _imm(self, expr, st):
        val = self._eval(expr, st.line_no, st.text)
        self._check_imm(val, st.line_no, st.text)
        return val & 0xFFFF

    def encode(self, st):
        opcode, fmt = INSTRUCTIONS[st.mnemonic]
        ops = st.operands
        if len(ops) != FORMAT_ARGC[fmt]:
            raise AsmError(st.line_no, f"{st.mnemonic}: ожидается операндов: {FORMAT_ARGC[fmt]}, "
                                       f"получено {len(ops)}", st.text)
        rd = rs = rt = imm = 0
        reg = lambda t: parse_reg(t, st.line_no, st.text)
        if fmt == "RRR":
            rd, rs, rt = reg(ops[0]), reg(ops[1]), reg(ops[2])
        elif fmt == "RR":
            rd, rs = reg(ops[0]), reg(ops[1])
        elif fmt == "C":
            rs, rt = reg(ops[0]), reg(ops[1])
        elif fmt == "RRI":
            rd, rs, imm = reg(ops[0]), reg(ops[1]), self._imm(ops[2], st)
        elif fmt == "CI":
            rs, imm = reg(ops[0]), self._imm(ops[1], st)
        elif fmt == "M":
            rd = reg(ops[0])
            m = _MEM_RE.match(ops[1])
            if m:
                rs = reg(m.group(2))
                imm = self._imm(m.group(1) if m.group(1).strip() else "0", st)
            else:                                   # абсолютный адрес: база R0
                rs, imm = 0, self._imm(ops[1], st)
        elif fmt == "J":
            imm = self._imm(ops[0], st)
            if imm >= ROM_WORDS:
                raise AsmError(st.line_no, f"адрес перехода 0x{imm:X} вне ROM", st.text)
        elif fmt == "JR":
            rs = reg(ops[0])
        elif fmt == "R":
            rd = reg(ops[0])
        word = (opcode << 24) | (rd << 20) | (rs << 16)
        word |= (rt << 12) if fmt in ("RRR", "C") else imm
        return word

    # ------------------------------------------------------------------ API
    def assemble(self, source):
        self.pass1(source.splitlines())
        self.pass2()
        return [st.word for st in self.text_stmts]

    def data_image(self):
        if not self.data:
            return []
        top = max(self.data) + 1
        return [self.data[a][0] if a in self.data else 0 for a in range(top)]

    # ------------------------------------------------------------------ вывод
    def write_outputs(self, base, src_name):
        os.makedirs(os.path.dirname(base) or ".", exist_ok=True)
        hdr = f"// Сгенерировано assembler.py из {os.path.basename(src_name)}\n"
        with open(base + ".hex", "w", encoding="utf-8") as f:
            f.write(hdr)
            for st in self.text_stmts:
                f.write(f"{st.word:08X}  // {st.addr:03X}: {st.mnemonic} {', '.join(st.operands)}\n")
        with open(base + ".bin", "w", encoding="utf-8") as f:
            f.write(hdr)
            for st in self.text_stmts:
                f.write(f"{st.word:032b}  // {st.addr:03X}: {st.mnemonic} {', '.join(st.operands)}\n")
        with open(base + "_data.hex", "w", encoding="utf-8") as f:
            f.write(hdr)
            for a, v in enumerate(self.data_image()):
                f.write(f"{v:04X}  // {a:02X}\n")
        with open(base + ".lst", "w", encoding="utf-8") as f:
            f.write(f"Листинг ассемблирования: {os.path.basename(src_name)}\n\n")
            f.write("АДРЕС  КОД       ИСХОДНАЯ СТРОКА\n")
            last_line = None
            for st in self.text_stmts:
                src = st.text if st.line_no != last_line else "    (продолжение псевдоинструкции)"
                f.write(f"{st.addr:03X}    {st.word:08X}  {st.line_no:4d}: {src}\n")
                last_line = st.line_no
            if self.data:
                f.write("\nСЕКЦИЯ ДАННЫХ (RAM)\n")
                for a in sorted(self.data):
                    v, ln, txt = self.data[a]
                    f.write(f"{a:03X}    {v:04X}      {ln:4d}: {txt}\n")
            f.write("\nТАБЛИЦА СИМВОЛОВ\n")
            for k in sorted(self.symbols, key=lambda k: (self.symbols[k], k)):
                f.write(f"  {k:<20s} = 0x{self.symbols[k] & 0xFFFF:04X} ({self.symbols[k]})\n")


# ---------------------------------------------------------------------------
# Сверка с эталонным машинным кодом
# ---------------------------------------------------------------------------
def read_mem_file(path):
    """Читает файл $readmemh/$readmemb (формат определяется по содержимому)."""
    words = []
    with open(path, encoding="utf-8") as f:
        for line in f:
            tok = line.split("//")[0].strip().replace("_", "")
            if not tok:
                continue
            tok = tok.split()[0]
            words.append(int(tok, 2) if re.fullmatch(r"[01]{32}", tok) else int(tok, 16))
    return words


def compare(words, ref_path):
    ref = read_mem_file(ref_path)
    ok = len(ref) == len(words)
    print(f"Сверка с эталоном {ref_path}: {len(words)} слов (ассемблер) / {len(ref)} слов (эталон)")
    for i in range(max(len(ref), len(words))):
        a = words[i] if i < len(words) else None
        b = ref[i] if i < len(ref) else None
        mark = "OK" if a == b else "РАЗЛИЧИЕ"
        if a != b:
            ok = False
        fa = f"{a:08X}" if a is not None else "--------"
        fb = f"{b:08X}" if b is not None else "--------"
        print(f"  {i:03X}: {fa}  {fb}  {mark}")
    print("РЕЗУЛЬТАТ: машинный код совпадает" if ok else "РЕЗУЛЬТАТ: обнаружены различия")
    return ok


def main(argv=None):
    ap = argparse.ArgumentParser(description="Ассемблер WAM-16")
    ap.add_argument("source", help="исходный файл .asm")
    ap.add_argument("-o", "--output", help="базовое имя выходных файлов (без расширения)")
    ap.add_argument("--compare", metavar="REF", help="сверить с эталонным .bin/.hex")
    args = ap.parse_args(argv)

    base = args.output or os.path.splitext(args.source)[0]
    with open(args.source, encoding="utf-8") as f:
        src = f.read()
    asm = Assembler()
    try:
        words = asm.assemble(src)
    except AsmError as e:
        print(f"{args.source}: ошибка: {e}", file=sys.stderr)
        return 1
    asm.write_outputs(base, args.source)
    print(f"{args.source}: {len(words)} команд, {len(asm.data_image())} слов данных -> {base}.hex/.bin/.lst")
    if args.compare:
        return 0 if compare(words, args.compare) else 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
