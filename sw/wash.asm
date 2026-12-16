; ============================================================================
; wash.asm — утилита «Стиральная машина» для консоли WAM-16
; Задание на оценку «4», вариант №23: таймер стиральной машины, режимы
; (Набор воды, Вращение, Слив, Отжим) с индикацией текущего шага на LED.
; Автор: Кельцин Н.М., ИУ5-51Б
;
; Управление (MMIO BTN, 0xFF05): бит0 START — старт / пауза / продолжить,
;                                 бит1 STOP — сброс, бит2 MODE — выбор программы.
; Индикация:
;   LEDS (0xFF02): бит0 Набор воды, бит1 Стирка (вращение), бит2 Слив,
;                  бит3 Отжим, бит4 Готово, бит5 Замок двери
;   SEG  (0xFF03): оставшееся время ММ:СС в BCD (перевод BIN->BCD программный)
;   LED_R(0xFF00): анимация барабана на матрице 4x4 (вода / вращение)
;   LEVEL(0xFF09): номер программы 1..3, STATUS (0xFF08): бит0 готово, бит1 пауза
; Время отсчитывается по кадрам: мост выдаёт FPS = 20 кадров в секунду.
;
; Регистры: R1 — программа (0..2), R2 — состояние, R3 — стадия (0..3),
;           R4 — секунд до конца стадии, R5 — счётчик кадров в секунде,
;           R6 — счётчик кадров анимации, R8 — секунд от начала стадии,
;           R7, R9..R13 — временные, R14 — SP, R15 — LR
; ============================================================================

; ---------- MMIO ----------
        .equ  LED_R,   0xFF00
        .equ  LED_G,   0xFF01
        .equ  LEDS,    0xFF02
        .equ  SEG,     0xFF03
        .equ  BTN,     0xFF05
        .equ  FRAME,   0xFF06
        .equ  STATUS,  0xFF08
        .equ  LEVEL,   0xFF09
; ---------- кнопки ----------
        .equ  B_START, 1 << 0
        .equ  B_STOP,  1 << 1
        .equ  B_MODE,  1 << 2
; ---------- состояния ----------
        .equ  ST_IDLE,  0
        .equ  ST_RUN,   1
        .equ  ST_PAUSE, 2
        .equ  ST_DONE,  3
; ---------- параметры ----------
        .equ  FPS,      20          ; кадров в секунду
        .equ  STAGES,   4
        .equ  PROGRAMS, 3
        .equ  LED_DONE, 1 << 4
        .equ  LED_LOCK, 1 << 5

; ============================================================================
        .data
; длительности стадий (секунды): [программа][стадия]
;              набор стирка слив отжим
dur:    .word    3,     6,    3,    4      ; 1 — Быстрая     (16 с)
        .word    5,    12,    4,    6      ; 2 — Обычная     (27 с)
        .word    8,    20,    5,   10      ; 3 — Интенсивная (43 с)
; кадры анимации барабана: две противоположные клетки на кольце 4x4
drum:   .word 0x8001, 0x4002, 0x2004, 0x1008, 0x0180, 0x0810
; уровень воды: 0..4 нижних строк матрицы
water:  .word 0x0000, 0xF000, 0xFF00, 0xFFF0, 0xFFFF
blink:  .word 0                     ; счётчик кадров для мигания
drum_i: .word 0                     ; текущий кадр анимации барабана

; ============================================================================
        .text
start:  LI    SP, 0x100             ; стек в конце RAM
        CLR   R1                    ; программа «Быстрая»
reset:  LI    R2, ST_IDLE
        CLR   R3                    ; стадия 0
        CALL  load_stage            ; R4 = длительность стадии
        CLR   R5
        CLR   R6
        CLR   R8
        JMP   render_all            ; завершить кадр: кнопка этого кадра уже обработана

; ================================================================ ГЛАВНЫЙ ЦИКЛ
main:
; ---------- 1. кнопки ----------
        LW    R7, BTN
        ANDI  R9, R7, B_STOP
        BNE   reset                 ; STOP — в исходное состояние
        ANDI  R9, R7, B_MODE
        BEQ   no_mode
        CMPI  R2, ST_IDLE
        BNE   no_mode               ; программу меняем только в ожидании
        INC   R1
        CMPI  R1, PROGRAMS
        BLT   m_ok
        CLR   R1
m_ok:   CALL  load_stage
no_mode:
        ANDI  R9, R7, B_START
        BEQ   no_start
        CMPI  R2, ST_RUN
        BEQ   to_pause
        CMPI  R2, ST_DONE
        BEQ   reset                 ; после «Готово» START — в ожидание
        LI    R2, ST_RUN            ; ОЖИДАНИЕ / ПАУЗА -> РАБОТА
        JMP   no_start
to_pause:
        LI    R2, ST_PAUSE
no_start:
; ---------- 2. отсчёт времени ----------
        CMPI  R2, ST_RUN
        BNE   render_all
        INC   R6                    ; анимация барабана
        CMPI  R3, 1
        BNE   an_spin
        ANDI  R9, R6, 3             ; стирка — медленно (раз в 4 кадра)
        BNE   an_done
        JMP   an_step
an_spin:
        CMPI  R3, 3
        BNE   an_done               ; отжим — быстро (каждый кадр)
an_step:
        LW    R9, drum_i
        INC   R9
        CMPI  R9, 6
        BLT   an_st
        CLR   R9
an_st:  SW    R9, drum_i
an_done:
        INC   R5
        CMPI  R5, FPS
        BLT   render_all            ; секунда ещё не прошла
        CLR   R5
        INC   R8
        DEC   R4                    ; секунд до конца стадии (флаг Z)
        BNE   render_all
        CLR   R8
        INC   R3                    ; следующая стадия
        CMPI  R3, STAGES
        BLT   next_st
        LI    R2, ST_DONE
        JMP   render_all
next_st:
        CALL  load_stage
; ---------- 3. индикация ----------
render_all:
        CALL  render
        SW    R0, FRAME             ; кадр готов (синхронизация с мостом)
        JMP   main

; ================================================================ ПОДПРОГРАММЫ
; ---------------------------------------------------------------- load_stage
; R4 = dur[R1 * 4 + R3]
load_stage:
        SHLI  R9, R1, 2
        ADD   R9, R9, R3
        LW    R4, dur(R9)
        RET

; ---------------------------------------------------------------- render
render: PUSH  LR                    ; вложенные вызовы bcd2
        LW    R12, blink
        INC   R12
        SW    R12, blink
; --- светодиоды стадий ---
        CMPI  R2, ST_DONE
        BNE   r_work
        LI    R10, LED_DONE
        SW    R10, LEDS
        SW    R0, LED_R
        ANDI  R10, R12, 8           ; мигающая зелёная матрица «готово»
        BEQ   r_g0
        LI    R10, 0xFFFF
r_g0:   SW    R10, LED_G
        JMP   r_seg
r_work: SW    R0, LED_G
        LI    R11, 1
        SHL   R10, R11, R3          ; светодиод текущей стадии
        CMPI  R2, ST_IDLE
        BEQ   r_leds
        ORI   R10, R10, LED_LOCK    ; дверь заблокирована
        CMPI  R2, ST_PAUSE
        BNE   r_leds
        ANDI  R11, R12, 8           ; в паузе светодиод стадии мигает
        BEQ   r_leds
        ANDI  R10, R10, LED_LOCK
r_leds: SW    R10, LEDS
; --- матрица: барабан ---
        CLR   R10
        CMPI  R2, ST_IDLE
        BEQ   r_mat
        CMPI  R3, 0
        BNE   r_m1
        ADDI  R11, R8, 1            ; набор: вода поднимается каждую секунду
        CMPI  R11, 4
        BLT   r_w
        LI    R11, 4
r_w:    LW    R10, water(R11)
        JMP   r_mat
r_m1:   CMPI  R3, 2
        BNE   r_m2
        LI    R11, 3                ; слив: вода опускается
        SUB   R11, R11, R8
        BGE   r_w
        CLR   R11
        JMP   r_w
r_m2:   LW    R11, drum_i           ; стирка и отжим: вращение барабана
        LW    R10, drum(R11)
r_mat:  SW    R10, LED_R
; --- индикатор: оставшееся время ММ:СС ---
r_seg:  CLR   R9                    ; R9 = всего секунд осталось
        CMPI  R2, ST_DONE
        BEQ   tot_d
        MOV   R9, R4
        MOV   R10, R3
tot_l:  INC   R10                   ; + длительности следующих стадий
        CMPI  R10, STAGES
        BGE   tot_d
        SHLI  R11, R1, 2
        ADD   R11, R11, R10
        LW    R11, dur(R11)
        ADD   R9, R9, R11
        JMP   tot_l
tot_d:  CLR   R12                   ; минуты = R9 / 60 (вычитанием)
mm_l:   CMPI  R9, 60
        BLT   mm_d
        ADDI  R9, R9, -60
        INC   R12
        JMP   mm_l
mm_d:   MOV   R13, R9               ; R13 = секунды
        MOV   R9, R12
        CALL  bcd2                  ; минуты -> 2 BCD-цифры
        SHLI  R12, R10, 12
        SHLI  R11, R11, 8
        OR    R12, R12, R11
        MOV   R9, R13
        CALL  bcd2                  ; секунды -> 2 BCD-цифры
        SHLI  R10, R10, 4
        OR    R12, R12, R10
        OR    R12, R12, R11
        SW    R12, SEG
; --- статус и номер программы ---
        CLR   R10
        CMPI  R2, ST_DONE
        BNE   r_s1
        LI    R10, 1
r_s1:   CMPI  R2, ST_PAUSE
        BNE   r_s2
        LI    R10, 2
r_s2:   SW    R10, STATUS
        ADDI  R10, R1, 1
        SW    R10, LEVEL
        POP   LR
        RET

; ---------------------------------------------------------------- bcd2
; R9 (0..99) -> R10 = десятки, R11 = единицы (деление вычитанием)
bcd2:   CLR   R10
b2_l:   CMPI  R9, 10
        BLT   b2_d
        ADDI  R9, R9, -10
        INC   R10
        JMP   b2_l
b2_d:   MOV   R11, R9
        RET
