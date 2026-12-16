// ============================================================================
// instr_rom.v — память команд (ROM) 512 x 32 бит, синхронное чтение
//   Инициализируется прошивкой через $readmemh (BIN = 0) или $readmemb
//   (BIN = 1). Незаполненные ячейки содержат HALT (0xFF000000).
// ============================================================================
`timescale 1ns/1ps
module instr_rom #(
    parameter AW        = 9,             // 2^9 = 512 слов
    parameter INIT_FILE = "",
    parameter BIN       = 0
) (
    input  wire          clk,
    input  wire [AW-1:0] addr,
    output reg  [31:0]   q
);
    reg [31:0] mem [0:(1<<AW)-1];
    integer i;

    initial begin
        for (i = 0; i < (1<<AW); i = i + 1)
            mem[i] = 32'hFF00_0000;
        if (INIT_FILE != "") begin
            if (BIN) $readmemb(INIT_FILE, mem);
            else     $readmemh(INIT_FILE, mem);
        end
    end

    always @(posedge clk)
        q <= mem[addr];

endmodule
