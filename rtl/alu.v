// ============================================================================
// alu.v — арифметико-логическое устройство WAM-16 (комбинационное)
// Флаги: Z — ноль, N — знак, C — перенос (ADD) / заём (SUB),
//        V — знаковое переполнение. Для логических операций C = V = 0.
// Операция PASSB передаёт операнд B на выход (используется TIMER_TICK:
//        B = маска истёкших таймеров, флаги Z/N вычисляются по ней).
// ============================================================================
`timescale 1ns/1ps
`include "defines.vh"

module alu (
    input  wire [15:0] a,      // операнд A (регистр RS)
    input  wire [15:0] b,      // операнд B (регистр RT, IMM16 или маска таймеров)
    input  wire [3:0]  op,     // код операции АЛУ
    output reg  [15:0] y,      // результат
    output wire        zf,     // Z
    output wire        nf,     // N
    output reg         cf,     // C
    output reg         vf      // V
);
    reg  [16:0] wide;                          // 17 бит для переноса/заёма

    always @(*) begin
        // значения по умолчанию — исключают образование защёлок
        wide = 17'd0;
        y    = 16'd0;
        cf   = 1'b0;
        vf   = 1'b0;
        case (op)
            `ALU_ADD: begin
                wide = {1'b0, a} + {1'b0, b};
                y    = wide[15:0];
                cf   = wide[16];
                vf   = (a[15] == b[15]) && (y[15] != a[15]);
            end
            `ALU_SUB: begin
                wide = {1'b0, a} - {1'b0, b};
                y    = wide[15:0];
                cf   = wide[16];                  // 1 = заём (a < b беззнаково)
                vf   = (a[15] != b[15]) && (y[15] != a[15]);
            end
            `ALU_AND:   y = a & b;
            `ALU_OR:    y = a | b;
            `ALU_XOR:   y = a ^ b;
            `ALU_NOT:   y = ~a;
            `ALU_SHL:   y = a << b[3:0];
            `ALU_SHR:   y = a >> b[3:0];
            `ALU_PASSB: y = b;
            default:    y = 16'd0;
        endcase
    end

    assign zf = (y == 16'd0);
    assign nf = y[15];

endmodule
