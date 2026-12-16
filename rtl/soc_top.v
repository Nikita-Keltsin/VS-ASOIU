// ============================================================================
// soc_top.v — система на кристалле «WAM-16 Console»
//   CPU_Core + Instruction ROM + Memory_Top (Data RAM + MMIO + банк таймеров)
// ============================================================================
`timescale 1ns/1ps
module soc_top #(
    parameter ROM_FILE = "",
    parameter ROM_BIN  = 0,          // 1 — прошивка в формате $readmemb
    parameter RAM_FILE = ""
) (
    input  wire        clk,
    input  wire        rst,
    input  wire [15:0] keys,         // клавиатура 4x4
    input  wire [7:0]  btn,          // кнопки START / STOP / MODE
    output wire [15:0] led_r,        // LED-матрица 4x4, красный
    output wire [15:0] led_g,        // LED-матрица 4x4, зелёный
    output wire [7:0]  leds,         // дискретные светодиоды
    output wire [15:0] seg,          // 7-сегментный индикатор (BCD)
    output wire [27:0] seg7,         // коды сегментов 4 разрядов
    output wire        frame_strobe, // кадр готов
    output wire [15:0] score,
    output wire [15:0] status,
    output wire [15:0] level,
    output wire [15:0] lives,
    output wire        halted
);
    /* verilator lint_off UNUSEDSIGNAL */
    wire [15:0] imem_addr;          // ROM 512 слов: используются биты [8:0]
    wire [31:0] imem_data;
    wire [15:0] dmem_addr, dmem_wd, dmem_rd;
    wire        dmem_we, dmem_re;
    wire        tt_tick;
    wire [15:0] tt_expired;
    wire [15:0] pc;                 // отладочный выход ядра (виден в VCD)
    /* verilator lint_on UNUSEDSIGNAL */

    cpu_core u_cpu (
        .clk(clk), .rst(rst),
        .imem_addr(imem_addr), .imem_data(imem_data),
        .dmem_addr(dmem_addr), .dmem_wd(dmem_wd),
        .dmem_we(dmem_we), .dmem_re(dmem_re), .dmem_rd(dmem_rd),
        .tt_tick(tt_tick), .tt_expired(tt_expired),
        .halted(halted), .pc_out(pc)
    );

    instr_rom #(.AW(9), .INIT_FILE(ROM_FILE), .BIN(ROM_BIN)) u_rom (
        .clk(clk), .addr(imem_addr[8:0]), .q(imem_data)
    );

    memory_top #(.RAM_FILE(RAM_FILE)) u_mem (
        .clk(clk), .rst(rst),
        .addr(dmem_addr), .wd(dmem_wd), .we(dmem_we), .re(dmem_re), .rd(dmem_rd),
        .tt_tick(tt_tick), .tt_expired(tt_expired),
        .keys_in(keys), .btn_in(btn),
        .led_r(led_r), .led_g(led_g), .leds(leds), .seg(seg),
        .frame_strobe(frame_strobe), .score(score), .status(status),
        .level(level), .lives(lives)
    );

    seg7_decoder u_seg7 (.bcd(seg), .seg7(seg7));

endmodule
