// ============================================================================
// soc_fpga.v — верхний уровень для синтеза: SoC с прошивкой игры
// «Whack-a-Mole» (пути к прошивке относительно каталога synth/)
// ============================================================================
module soc_fpga (
    input  wire        clk,
    input  wire        rst,
    input  wire [15:0] keys,
    input  wire [7:0]  btn,
    output wire [15:0] led_r,
    output wire [15:0] led_g,
    output wire [7:0]  leds,
    output wire [27:0] seg7,
    output wire        frame_strobe,
    output wire [15:0] score,
    output wire [15:0] lives,
    output wire        halted
);
    wire [15:0] seg, status, level;
    soc_top #(.ROM_FILE("../build/mole.hex"), .ROM_BIN(0),
              .RAM_FILE("../build/mole_data.hex")) u_soc (
        .clk(clk), .rst(rst), .keys(keys), .btn(btn),
        .led_r(led_r), .led_g(led_g), .leds(leds), .seg(seg), .seg7(seg7),
        .frame_strobe(frame_strobe), .score(score), .status(status),
        .level(level), .lives(lives), .halted(halted)
    );
endmodule
