// ============================================================================
// data_ram.v — память данных (RAM) 256 x 16 бит
//   Синхронная запись и синхронное чтение (выводится в Block RAM при синтезе).
//   Начальное содержимое (секция .data программы) — через $readmemh.
// ============================================================================
`timescale 1ns/1ps
module data_ram #(
    parameter AW        = 8,
    parameter INIT_FILE = ""
) (
    input  wire          clk,
    input  wire          we,
    input  wire          re,
    input  wire [AW-1:0] addr,
    input  wire [15:0]   wd,
    output reg  [15:0]   q
);
    reg [15:0] mem [0:(1<<AW)-1];
    integer i;

    initial begin
        for (i = 0; i < (1<<AW); i = i + 1)
            mem[i] = 16'h0000;
        if (INIT_FILE != "")
            $readmemh(INIT_FILE, mem);
        q = 16'h0000;
    end

    always @(posedge clk) begin
        if (we) mem[addr] <= wd;
        if (re) q <= mem[addr];
    end

endmodule
