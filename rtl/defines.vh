// ============================================================================
// defines.vh — общие константы архитектуры WAM-16
// Курсовая работа «Вычислительные средства АСОИУ»
// Вариант: «3» — №15, «4» — №23, «5» — №9 «Whack-a-Mole»
// Автор: Кельцин Н.М., ИУ5-51Б
// ----------------------------------------------------------------------------
// Формат команды (32 бита):
//   [31:24] OPCODE  — код операции
//   [23:20] RD      — регистр-приёмник (для SW — регистр с данными)
//   [19:16] RS      — первый регистр-источник / база адреса
//   [15:12] RT      — второй регистр-источник (только R-формат)
//   [15:0]  IMM16   — непосредственный операнд / адрес (I- и J-формат)
// ============================================================================
`ifndef WAM16_DEFINES_VH
`define WAM16_DEFINES_VH

// ---------------------------- Коды операций ---------------------------------
// R-формат: регистр-регистр
`define OP_NOP    8'h00
`define OP_ADD    8'h01
`define OP_SUB    8'h02
`define OP_AND    8'h03
`define OP_OR     8'h04
`define OP_XOR    8'h05
`define OP_NOT    8'h06
`define OP_SHL    8'h07
`define OP_SHR    8'h08
`define OP_CMP    8'h09
// I-формат: регистр-константа
`define OP_ADDI   8'h10
`define OP_ANDI   8'h11
`define OP_ORI    8'h12
`define OP_XORI   8'h13
`define OP_SHLI   8'h14
`define OP_SHRI   8'h15
`define OP_CMPI   8'h16
// Обращение к памяти
`define OP_LW     8'h20
`define OP_SW     8'h21
// Передача управления (J-формат, абсолютный адрес)
`define OP_JMP    8'h30
`define OP_BEQ    8'h31
`define OP_BNE    8'h32
`define OP_BLT    8'h33
`define OP_BGE    8'h34
`define OP_BLTU   8'h35
`define OP_BGEU   8'h36
`define OP_CALL   8'h37
`define OP_JR     8'h38
// Кастомные инструкции (аппаратное ускорение, вариант «Whack-a-Mole»)
`define OP_TTICK  8'h40   // TIMER_TICK rd — декремент всех 16 таймеров кротов за такт
`define OP_RND    8'h41   // RND rd        — чтение аппаратного LFSR
// Останов
`define OP_HALT   8'hFF

// ---------------------------- Операции АЛУ ----------------------------------
`define ALU_ADD   4'd0
`define ALU_SUB   4'd1
`define ALU_AND   4'd2
`define ALU_OR    4'd3
`define ALU_XOR   4'd4
`define ALU_NOT   4'd5
`define ALU_SHL   4'd6
`define ALU_SHR   4'd7
`define ALU_PASSB 4'd9

// ---------------------------- Источник операнда B АЛУ -----------------------
`define B_REG     2'd0    // защёлка B (регистр RT)
`define B_IMM     2'd1    // IMM16
`define B_TT      2'd2    // маска истёкших таймеров (TIMER_TICK)

// ---------------------------- Состояния УУ ----------------------------------
`define S_FETCH   3'd0
`define S_DECODE  3'd1
`define S_EXEC    3'd2
`define S_MEM     3'd3
`define S_WB      3'd4
`define S_HALT    3'd5

// ---------------------------- Источник ALUOut -------------------------------
`define AO_ALU    2'd0
`define AO_PC     2'd1
`define AO_LFSR   2'd2

// ---------------------------- Карта MMIO (0xFF00..0xFF1F) -------------------
// Регистры периферии (адрес & 0x000F, бит 4 адреса = 0):
`define IO_LED_R   4'h0   // R/W  LED-матрица 4x4, красный цвет (кроты), бит i = клетка i
`define IO_LED_G   4'h1   // R/W  LED-матрица 4x4, зелёный цвет (попадания)
`define IO_LEDS    4'h2   // R/W  8 дискретных светодиодов (стадии стиральной машины)
`define IO_SEG     4'h3   // R/W  4-разрядный 7-сегментный индикатор (4 BCD-цифры)
`define IO_KEYS    4'h4   // R    клавиатура 4x4: бит i = клавиша i нажата в этом кадре
`define IO_BTN     4'h5   // R    кнопки: бит0 START, бит1 STOP, бит2 MODE
`define IO_FRAME   4'h6   // W    запись = кадр готов (строб для моста)
`define IO_SCORE   4'h7   // R/W  счёт
`define IO_STATUS  4'h8   // R/W  бит0 = игра окончена / программа завершена, бит1 = пауза
`define IO_LEVEL   4'h9   // R/W  уровень / номер программы
`define IO_LIVES   4'hA   // R/W  жизни
`define IO_ACTIVE  4'hB   // R    маска активных (ненулевых) таймеров кротов
// 0xFF10..0xFF1F — банк таймеров кротов MOLE_T[0..15] (R/W, 8 бит)

`endif
