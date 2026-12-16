// ============================================================================
// mmio.v — регистры периферии консоли (0xFF00..0xFF0F)
//
//   0xFF00 LED_R   R/W  LED-матрица 4x4, красный (кроты); бит i = клетка i,
//                       клетка i: строка i/4, столбец i%4
//   0xFF01 LED_G   R/W  LED-матрица 4x4, зелёный (попадания)
//   0xFF02 LEDS    R/W  8 дискретных светодиодов (стадии стиральной машины)
//   0xFF03 SEG     R/W  7-сегментный индикатор: 4 BCD-цифры
//   0xFF04 KEYS    R    клавиатура 4x4 (бит i = клавиша i нажата в этом кадре)
//   0xFF05 BTN     R    кнопки: бит0 START, бит1 STOP, бит2 MODE
//   0xFF06 FRAME   W    запись формирует строб frame_strobe (1 такт)
//   0xFF07 SCORE   R/W  счёт
//   0xFF08 STATUS  R/W  бит0 — конец игры / программы, бит1 — пауза
//   0xFF09 LEVEL   R/W  уровень / номер программы
//   0xFF0A LIVES   R/W  жизни
//   0xFF0B ACTIVE  R    маска активных таймеров кротов (из timer_bank)
//
// Чтение синхронное, невыбранные адреса читаются как 0.
// ============================================================================
`timescale 1ns/1ps
`include "defines.vh"

module mmio (
    input  wire        clk,
    input  wire        rst,
    input  wire        sel,
    input  wire        we,
    input  wire        re,
    input  wire [3:0]  addr,
    input  wire [15:0] wd,
    output reg  [15:0] q,
    // входы периферии
    input  wire [15:0] keys_in,
    input  wire [7:0]  btn_in,
    input  wire [15:0] active_in,
    // выходы периферии
    output reg  [15:0] led_r,
    output reg  [15:0] led_g,
    output reg  [7:0]  leds,
    output reg  [15:0] seg,
    output reg         frame_strobe,
    output reg  [15:0] score,
    output reg  [15:0] status,
    output reg  [15:0] level,
    output reg  [15:0] lives
);
    always @(posedge clk) begin
        if (rst) begin
            led_r <= 16'd0; led_g <= 16'd0; leds <= 8'd0; seg <= 16'd0;
            score <= 16'd0; status <= 16'd0; level <= 16'd0; lives <= 16'd0;
            frame_strobe <= 1'b0;
            q <= 16'd0;
        end else begin
            frame_strobe <= sel && we && (addr == `IO_FRAME);

            if (sel && we) begin
                case (addr)
                    `IO_LED_R:  led_r  <= wd;
                    `IO_LED_G:  led_g  <= wd;
                    `IO_LEDS:   leds   <= wd[7:0];
                    `IO_SEG:    seg    <= wd;
                    `IO_SCORE:  score  <= wd;
                    `IO_STATUS: status <= wd;
                    `IO_LEVEL:  level  <= wd;
                    `IO_LIVES:  lives  <= wd;
                    default: ;                    // KEYS, BTN, ACTIVE — только чтение
                endcase
            end

            if (sel && re) begin
                case (addr)
                    `IO_LED_R:  q <= led_r;
                    `IO_LED_G:  q <= led_g;
                    `IO_LEDS:   q <= {8'h00, leds};
                    `IO_SEG:    q <= seg;
                    `IO_KEYS:   q <= keys_in;
                    `IO_BTN:    q <= {8'h00, btn_in};
                    `IO_SCORE:  q <= score;
                    `IO_STATUS: q <= status;
                    `IO_LEVEL:  q <= level;
                    `IO_LIVES:  q <= lives;
                    `IO_ACTIVE: q <= active_in;
                    default:    q <= 16'd0;
                endcase
            end
        end
    end
endmodule
