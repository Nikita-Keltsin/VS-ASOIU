// ============================================================================
// memory_top.v — подсистема памяти данных: дешифратор адреса + RAM + MMIO
//
//   0x0000..0x00FF  Data RAM (256 x 16)
//   0xFF00..0xFF0F  регистры периферии (mmio)
//   0xFF10..0xFF1F  банк таймеров кротов (timer_bank)
//   прочие адреса   чтение = 0, запись игнорируется
// ============================================================================
`timescale 1ns/1ps
module memory_top #(
    parameter RAM_FILE = ""
) (
    input  wire        clk,
    input  wire        rst,
    input  wire [15:0] addr,
    input  wire [15:0] wd,
    input  wire        we,
    input  wire        re,
    output wire [15:0] rd,
    // ускоритель TIMER_TICK
    input  wire        tt_tick,
    output wire [15:0] tt_expired,
    // периферия
    input  wire [15:0] keys_in,
    input  wire [7:0]  btn_in,
    output wire [15:0] led_r,
    output wire [15:0] led_g,
    output wire [7:0]  leds,
    output wire [15:0] seg,
    output wire        frame_strobe,
    output wire [15:0] score,
    output wire [15:0] status,
    output wire [15:0] level,
    output wire [15:0] lives
);
    // ---------------- дешифратор адреса -------------------------------------
    wire sel_ram = (addr[15:8] == 8'h00);
    wire sel_io  = (addr[15:4] == 12'hFF0);
    wire sel_tmr = (addr[15:4] == 12'hFF1);

    reg [1:0] src_q;                    // 1 — RAM, 2 — MMIO, 3 — таймеры
    always @(posedge clk) begin
        if (rst)     src_q <= 2'd0;
        else if (re) src_q <= sel_ram ? 2'd1 : sel_io ? 2'd2 : sel_tmr ? 2'd3 : 2'd0;
    end

    wire [15:0] ram_q, io_q, tmr_q, active;

    data_ram #(.AW(8), .INIT_FILE(RAM_FILE)) u_ram (
        .clk(clk), .we(we & sel_ram), .re(re & sel_ram),
        .addr(addr[7:0]), .wd(wd), .q(ram_q)
    );

    mmio u_mmio (
        .clk(clk), .rst(rst), .sel(sel_io), .we(we), .re(re),
        .addr(addr[3:0]), .wd(wd), .q(io_q),
        .keys_in(keys_in), .btn_in(btn_in), .active_in(active),
        .led_r(led_r), .led_g(led_g), .leds(leds), .seg(seg),
        .frame_strobe(frame_strobe), .score(score), .status(status),
        .level(level), .lives(lives)
    );

    timer_bank u_tmr (
        .clk(clk), .rst(rst), .tick(tt_tick),
        .sel(sel_tmr), .we(we), .re(re), .addr(addr[3:0]), .wd(wd), .q(tmr_q),
        .expired(tt_expired), .active(active)
    );

    assign rd = (src_q == 2'd1) ? ram_q :
                (src_q == 2'd2) ? io_q  :
                (src_q == 2'd3) ? tmr_q : 16'h0000;

endmodule
