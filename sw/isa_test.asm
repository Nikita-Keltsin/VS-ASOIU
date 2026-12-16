; ============================================================================
; isa_test.asm — самопроверяющийся тест всей системы команд WAM-16
; Результаты записываются в RAM[0x80..0x9F]; тестбенч tb_isa.v сравнивает
; их с эталоном. Бит в слове MASK (RAM[0x90]) = 1 означает, что
; соответствующий условный переход сработал правильно.
; ============================================================================
        .equ  RES,    0x80
        .equ  LED_G,  0xFF01
        .equ  LEDS,   0xFF02
        .equ  KEYS,   0xFF04
        .equ  BTN,    0xFF05
        .equ  FRAME,  0xFF06
        .equ  SCORE,  0xFF07
        .equ  ACTIVE, 0xFF0B
        .equ  MOLE_T, 0xFF10

        .text
        LI    R1, 5
        LI    R2, 3
; ---------- арифметика и логика (R-формат) ----------
        ADD   R3, R1, R2
        SW    R3, RES+0x0        ; 8
        SUB   R3, R1, R2
        SW    R3, RES+0x1        ; 2
        AND   R3, R1, R2
        SW    R3, RES+0x2        ; 1
        OR    R3, R1, R2
        SW    R3, RES+0x3        ; 7
        XOR   R3, R1, R2
        SW    R3, RES+0x4        ; 6
        NOT   R3, R1
        SW    R3, RES+0x5        ; 0xFFFA
        SHL   R3, R1, R2
        SW    R3, RES+0x6        ; 40
        LI    R4, 1
        SHR   R3, R1, R4
        SW    R3, RES+0x7        ; 2
; ---------- I-формат ----------
        ADDI  R3, R1, 100
        SW    R3, RES+0x8        ; 105
        ANDI  R3, R1, 4
        SW    R3, RES+0x9        ; 4
        ORI   R3, R1, 0x10
        SW    R3, RES+0xA        ; 0x15
        XORI  R3, R1, 0xF
        SW    R3, RES+0xB        ; 0xA
        SHLI  R3, R1, 4
        SW    R3, RES+0xC        ; 0x50
        SHRI  R3, R1, 2
        SW    R3, RES+0xD        ; 1
; ---------- кастомная TIMER_TICK ----------
        LI    R5, 1
        SW    R5, MOLE_T+0       ; таймер 0  = 1
        SW    R5, MOLE_T+15      ; таймер 15 = 1
        LI    R5, 3
        SW    R5, MOLE_T+5       ; таймер 5  = 3
        TIMER_TICK R3            ; все таймеры -1 за один такт
        SW    R3, RES+0xE        ; 0x8001 — истекли таймеры 0 и 15
        LW    R3, MOLE_T+5
        SW    R3, RES+0xF        ; 0x0002 — таймер 5 уменьшился
; ---------- флаги и условные переходы ----------
        CLR   R6                 ; маска пройденных проверок
        CMP   R1, R2             ; 5 vs 3
        BEQ   f0
        ORI   R6, R6, 0x001      ; BEQ не должен сработать
f0:     CMP   R1, R2
        BNE   t1
        JMP   f1
t1:     ORI   R6, R6, 0x002      ; BNE должен сработать
f1:     CMP   R1, R2
        BGE   t2
        JMP   f2
t2:     ORI   R6, R6, 0x004      ; 5 >= 3
f2:     CMP   R1, R2
        BLT   f3
        ORI   R6, R6, 0x008      ; 5 < 3 — ложно
f3:     LI    R7, -1             ; 0xFFFF
        CMP   R7, R1             ; -1 vs 5
        BLT   t4
        JMP   f4
t4:     ORI   R6, R6, 0x010      ; знаковое: -1 < 5
f4:     CMP   R7, R1
        BGEU  t5
        JMP   f5
t5:     ORI   R6, R6, 0x020      ; беззнаковое: 0xFFFF >= 5
f5:     CMP   R1, R7
        BLTU  t6
        JMP   f6
t6:     ORI   R6, R6, 0x040      ; беззнаковое: 5 < 0xFFFF
f6:     LI    R8, 0x7FFF
        ADDI  R8, R8, 1          ; переполнение: N=1, V=1
        BGE   t7
        JMP   f7
t7:     ORI   R6, R6, 0x080      ; N^V = 0 -> BGE
f7:     CMP   R2, R2
        BEQ   t8
        JMP   f8
t8:     ORI   R6, R6, 0x100      ; равенство
f8:     SW    R6, RES+0x10       ; ожидается 0x01FF (все 9 проверок)
; ---------- память ----------
        LI    R9, 0x1234
        LI    R11, 0x30
        SW    R9, 0x10(R11)      ; RAM[0x40] = 0x1234 (база + смещение)
        LW    R10, 0x40(R0)
        SW    R10, RES+0x11      ; 0x1234
; ---------- CALL / RET ----------
        CALL  subr
after_call:
        SW    R12, RES+0x12      ; 0x55
; ---------- стек PUSH / POP ----------
        LI    SP, 0xF0
        PUSH  R9
        POP   R13
        SW    R13, RES+0x13      ; 0x1234
        SW    SP,  RES+0x14      ; 0xF0 — указатель стека восстановлен
; ---------- безусловный переход ----------
        LI    R3, 0x77
        JMP   skip
        LI    R3, 0xBAD          ; не должна выполниться
skip:   SW    R3, RES+0x15       ; 0x77
; ---------- кастомная RND ----------
        RND   R1
        RND   R2
        CMP   R1, R2
        BNE   rnd_ok
        LI    R1, 0
        JMP   rnd_st
rnd_ok: LI    R1, 1
rnd_st: SW    R1, RES+0x16       ; 1 — два чтения LFSR различаются
; ---------- MMIO ----------
        SW    R9, SCORE
        LW    R3, SCORE
        SW    R3, RES+0x17       ; 0x1234
        LI    R4, 0x1A5
        SW    R4, LEDS
        LW    R3, LEDS
        SW    R3, RES+0x18       ; 0x00A5 (дискретные светодиоды — 8 бит)
        LW    R3, KEYS
        SW    R3, RES+0x19       ; 0x0005 (выставлено тестбенчем)
        SW    R0, FRAME          ; строб кадра (тестбенч считает)
; ---------- R0 всегда 0 ----------
        ADDI  R0, R0, 5
        SW    R0, RES+0x1A       ; 0
; ---------- регистр R15 после CALL ----------
        SW    LR, RES+0x1B       ; адрес возврата, записанный CALL
        LI    R3, after_call
        SW    R3, RES+0x1C       ; эталон: адрес метки после CALL
; ---------- TIMER_TICK: маска ACTIVE, флаг Z, повторные тики ----------
        LW    R3, ACTIVE
        SW    R3, RES+0x1D       ; 0x0020 — активен только таймер 5 (=2)
        CLR   R6
        TIMER_TICK R3            ; 2 -> 1, никто не истёк: Z = 1
        BNE   tt_nz
        LI    R6, 1
tt_nz:  SW    R6, RES+0x1E       ; 1 — флаг Z установлен
        TIMER_TICK R3            ; 1 -> 0: истёк таймер 5
        SW    R3, RES+0x1F       ; 0x0020
        LI    R4, 0x1A5
        SW    R4, LED_G
        LW    R3, LED_G
        SW    R3, RES+0x20       ; 0x01A5 — матрица 4x4 (16 бит)
        LW    R3, BTN
        SW    R3, RES+0x21       ; 0x0003 (выставлено тестбенчем)
        HALT

subr:   LI    R12, 0x55
        RET
