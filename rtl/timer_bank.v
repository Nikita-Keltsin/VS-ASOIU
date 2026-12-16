// ============================================================================
// timer_bank.v — банк таймеров жизни кротов (аппаратный ускоритель TIMER_TICK)
//
//   16 восьмиразрядных таймеров MOLE_T[0..15], отображённых на адреса
//   0xFF10..0xFF1F. Программа записывает в таймер время жизни крота (в кадрах).
//
//   По стробу tick (команда TIMER_TICK) ВСЕ ненулевые таймеры одновременно
//   уменьшаются на 1 за один такт. Комбинационные выходы:
//     expired[i] = (MOLE_T[i] == 1) — таймер истекает на этом тике
//                                      (маска возвращается командой в rd);
//     active[i]  = (MOLE_T[i] != 0) — крот сейчас на поле (регистр ACTIVE).
// ============================================================================
`timescale 1ns/1ps
module timer_bank (
    input  wire        clk,
    input  wire        rst,
    input  wire        tick,       // строб TIMER_TICK
    input  wire        sel,        // обращение к окну 0xFF10..0xFF1F
    input  wire        we,
    input  wire        re,
    input  wire [3:0]  addr,       // номер таймера
    /* verilator lint_off UNUSEDSIGNAL */
    input  wire [15:0] wd,         // таймеры 8-битные: используются биты [7:0]
    /* verilator lint_on UNUSEDSIGNAL */
    output reg  [15:0] q,
    output wire [15:0] expired,
    output wire [15:0] active
);
    reg [7:0] t [0:15];
    integer i;

    always @(posedge clk) begin
        if (rst) begin
            for (i = 0; i < 16; i = i + 1)
                t[i] <= 8'd0;
            q <= 16'd0;
        end else begin
            // параллельный декремент: 16 вычитателей работают одновременно
            if (tick)
                for (i = 0; i < 16; i = i + 1)
                    if (t[i] != 8'd0)
                        t[i] <= t[i] - 8'd1;
            // запись программой (в одном такте с tick не встречается:
            // tick формируется в EXEC, запись — в MEM)
            if (sel && we)
                t[addr] <= wd[7:0];
            if (sel && re)
                q <= {8'h00, t[addr]};
        end
    end

    genvar g;
    generate
        for (g = 0; g < 16; g = g + 1) begin : g_mask
            assign expired[g] = (t[g] == 8'd1);
            assign active[g]  = (t[g] != 8'd0);
        end
    endgenerate

endmodule
