// ============================================================================
// tb_isa.v — самопроверяющийся тест системы команд (программа isa_test.asm)
//   Тестбенч выставляет KEYS = 5, запускает процессор до HALT, затем
//   сравнивает RAM[0x80..0x9B] с эталонными значениями и проверяет
//   строб FRAME. Диаграммы — build/tb_isa.vcd.
// ============================================================================
`timescale 1ns/1ps

module tb_isa;
    parameter ROM_FILE = "build/isa_test.hex";

    reg clk = 1'b0;
    reg rst = 1'b1;
    always #5 clk = ~clk;

    wire [15:0] led_r, led_g, seg, score, status, level, lives;
    wire [27:0] seg7;
    wire [7:0]  leds;
    wire        frame, halted;

    soc_top #(.ROM_FILE(ROM_FILE), .ROM_BIN(0), .RAM_FILE("")) dut (
        .clk(clk), .rst(rst), .keys(16'h0005), .btn(8'h03),
        .led_r(led_r), .led_g(led_g), .leds(leds), .seg(seg), .seg7(seg7),
        .frame_strobe(frame), .score(score), .status(status),
        .level(level), .lives(lives), .halted(halted)
    );

    wire [15:0] PC    = dut.u_cpu.u_pc.pc;
    wire [2:0]  STATE = dut.u_cpu.u_cu.state;
    wire [31:0] IR    = dut.u_cpu.ir;
    wire [3:0]  FLAGS = {dut.u_cpu.z_f, dut.u_cpu.n_f, dut.u_cpu.c_f, dut.u_cpu.v_f};

    integer frames = 0;
    always @(posedge clk) if (frame) frames = frames + 1;

    reg [15:0] expected [0:33];
    reg [8*64-1:0] names [0:33];
    integer i, errors, cycles;

    initial begin
        expected[ 0] = 16'd8;      names[ 0] = "ADD";
        expected[ 1] = 16'd2;      names[ 1] = "SUB";
        expected[ 2] = 16'd1;      names[ 2] = "AND";
        expected[ 3] = 16'd7;      names[ 3] = "OR";
        expected[ 4] = 16'd6;      names[ 4] = "XOR";
        expected[ 5] = 16'hFFFA;   names[ 5] = "NOT";
        expected[ 6] = 16'd40;     names[ 6] = "SHL";
        expected[ 7] = 16'd2;      names[ 7] = "SHR";
        expected[ 8] = 16'd105;    names[ 8] = "ADDI";
        expected[ 9] = 16'd4;      names[ 9] = "ANDI";
        expected[10] = 16'h15;     names[10] = "ORI";
        expected[11] = 16'hA;      names[11] = "XORI";
        expected[12] = 16'h50;     names[12] = "SHLI";
        expected[13] = 16'd1;      names[13] = "SHRI";
        expected[14] = 16'h8001;   names[14] = "TIMER_TICK expired mask";
        expected[15] = 16'h0002;   names[15] = "TIMER_TICK decrement 3->2";
        expected[16] = 16'h01FF;   names[16] = "FLAGS/BEQ..BGEU (mask)";
        expected[17] = 16'h1234;   names[17] = "SW/LW base+offset";
        expected[18] = 16'h55;     names[18] = "CALL/RET";
        expected[19] = 16'h1234;   names[19] = "PUSH/POP";
        expected[20] = 16'hF0;     names[20] = "SP after PUSH/POP";
        expected[21] = 16'h77;     names[21] = "JMP";
        expected[22] = 16'd1;      names[22] = "RND (two values differ)";
        expected[23] = 16'h1234;   names[23] = "MMIO SCORE R/W";
        expected[24] = 16'h00A5;   names[24] = "MMIO LEDS (8 bit)";
        expected[25] = 16'h0005;   names[25] = "MMIO KEYS";
        expected[26] = 16'h0000;   names[26] = "R0 == 0";
        expected[27] = 16'h0000;   names[27] = "LR (return address)";
        expected[28] = 16'h0000;   names[28] = "(reference: after_call)";
        expected[29] = 16'h0020;   names[29] = "ACTIVE mask";
        expected[30] = 16'h0001;   names[30] = "TIMER_TICK Z flag (none)";
        expected[31] = 16'h0020;   names[31] = "TIMER_TICK expired 1->0";
        expected[32] = 16'h01A5;   names[32] = "MMIO LED_G (16 bit)";
        expected[33] = 16'h0003;   names[33] = "MMIO BTN";

        $dumpfile("build/tb_isa.vcd");
        $dumpvars(0, tb_isa);

        repeat (2) @(posedge clk);
        @(negedge clk) rst = 1'b0;
        cycles = 0;
        while (!halted && cycles < 20000) begin
            @(posedge clk);
            cycles = cycles + 1;
        end

        // адрес возврата CALL должен совпасть с адресом метки after_call (RAM[0x9C])
        expected[27] = dut.u_mem.u_ram.mem[8'h9C];
        expected[28] = dut.u_mem.u_ram.mem[8'h9C];

        errors = 0;
        $display("=== tb_isa: тест системы команд (%0d тактов) ===", cycles);
        for (i = 0; i < 34; i = i + 1) begin
            if (dut.u_mem.u_ram.mem[8'h80 + i] === expected[i])
                $display("  [%02h] %-28s = %04h  OK", i[7:0] + 8'h80, names[i], dut.u_mem.u_ram.mem[8'h80 + i]);
            else begin
                $display("  [%02h] %-28s = %04h  ожидалось %04h  ОШИБКА", i[7:0] + 8'h80, names[i],
                         dut.u_mem.u_ram.mem[8'h80 + i], expected[i]);
                errors = errors + 1;
            end
        end
        if (frames == 1) $display("  FRAME strobe: %0d  OK", frames);
        else begin $display("  FRAME strobe: %0d  ОШИБКА", frames); errors = errors + 1; end
        if (!halted) begin $display("  HALT не достигнут  ОШИБКА"); errors = errors + 1; end

        if (errors == 0) $display("=== РЕЗУЛЬТАТ: PASS (36 проверок) ===");
        else             $display("=== РЕЗУЛЬТАТ: FAIL, ошибок: %0d ===", errors);
        $finish;
    end
endmodule
