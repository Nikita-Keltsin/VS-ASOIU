// ============================================================================
// program_counter.v — счётчик команд (адресует 32-битные слова ROM)
//   load имеет приоритет над inc. Сброс синхронный, в 0.
// ============================================================================
`timescale 1ns/1ps
module program_counter (
    input  wire        clk,
    input  wire        rst,
    input  wire        inc,     // PC <= PC + 1 (стадия FETCH)
    input  wire        load,    // PC <= d     (переходы, CALL, JR)
    input  wire [15:0] d,
    output reg  [15:0] pc
);
    always @(posedge clk) begin
        if (rst)       pc <= 16'd0;
        else if (load) pc <= d;
        else if (inc)  pc <= pc + 16'd1;
    end
endmodule
