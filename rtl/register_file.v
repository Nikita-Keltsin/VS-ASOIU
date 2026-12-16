// ============================================================================
// register_file.v — регистровый файл 16 x 16 бит
//   * R0 аппаратно равен нулю (запись в R0 игнорируется);
//   * два асинхронных порта чтения, один синхронный порт записи;
//   * синхронный сброс обнуляет все регистры.
// Соглашение: R14 = SP (указатель стека), R15 = LR (адрес возврата CALL).
// ============================================================================
`timescale 1ns/1ps
module register_file (
    input  wire        clk,
    input  wire        rst,     // синхронный сброс, активный уровень 1
    input  wire        we,      // разрешение записи
    input  wire [3:0]  ra1,     // адрес порта чтения 1
    input  wire [3:0]  ra2,     // адрес порта чтения 2
    input  wire [3:0]  wa,      // адрес порта записи
    input  wire [15:0] wd,      // данные для записи
    output wire [15:0] rd1,     // данные порта 1
    output wire [15:0] rd2      // данные порта 2
);
    reg [15:0] regs [0:15];
    integer i;

    always @(posedge clk) begin
        if (rst) begin
            for (i = 0; i < 16; i = i + 1)
                regs[i] <= 16'd0;
        end else if (we && (wa != 4'd0)) begin
            regs[wa] <= wd;
        end
    end

    assign rd1 = (ra1 == 4'd0) ? 16'd0 : regs[ra1];
    assign rd2 = (ra2 == 4'd0) ? 16'd0 : regs[ra2];

endmodule
