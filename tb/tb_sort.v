// ============================================================================
// tb_sort.v — автоматический тестбенч программы «Сортировка выбором»
//   Для каждого тестового массива: сброс -> запись N и элементов в RAM ->
//   запуск -> ожидание HALT -> проверка, что RAM[1..N] отсортирован по
//   возрастанию (знаковое сравнение), является перестановкой исходного
//   массива, а ячейки за пределами массива не изменены.
//   Прошивка: ROM_FILE / ROM_BIN (ручной машинный код или вывод ассемблера).
// ============================================================================
`timescale 1ns/1ps

module tb_sort;
    parameter ROM_FILE = "sw/sort_manual.bin";
    parameter ROM_BIN  = 1;
    parameter VCD_FILE = "build/tb_sort.vcd";

    reg clk = 1'b0;
    reg rst = 1'b1;
    always #5 clk = ~clk;

    wire [15:0] led_r, led_g, seg, score, status, level, lives;
    wire [7:0]  leds;
    wire        frame, halted;

    soc_top #(.ROM_FILE(ROM_FILE), .ROM_BIN(ROM_BIN), .RAM_FILE("")) dut (
        .clk(clk), .rst(rst), .keys(16'h0000), .btn(8'h00),
        .led_r(led_r), .led_g(led_g), .leds(leds), .seg(seg),
        .frame_strobe(frame), .score(score), .status(status),
        .level(level), .lives(lives), .halted(halted)
    );

    // зонды для временных диаграмм
    wire [15:0] PC    = dut.u_cpu.u_pc.pc;
    wire [2:0]  STATE = dut.u_cpu.u_cu.state;
    wire [31:0] IR    = dut.u_cpu.ir;
    wire [15:0] R2_I  = dut.u_cpu.u_rf.regs[2];
    wire [15:0] R3_J  = dut.u_cpu.u_rf.regs[3];
    wire [15:0] R4_MIN= dut.u_cpu.u_rf.regs[4];
    wire [15:0] A0 = dut.u_mem.u_ram.mem[1];
    wire [15:0] A1 = dut.u_mem.u_ram.mem[2];
    wire [15:0] A2 = dut.u_mem.u_ram.mem[3];
    wire [15:0] A3 = dut.u_mem.u_ram.mem[4];
    wire [15:0] A6 = dut.u_mem.u_ram.mem[7];

    reg  [15:0] src [0:15];      // исходный массив
    reg  [15:0] ref [0:15];      // эталон (отсортирован тестбенчем)
    reg  [15:0] tmp;
    integer n, i, j, k, cycles, errors, cases, total_cycles, seed;
    reg ok;

    // эталонная сортировка вставками (знаковая)
    task make_ref;
        begin
            for (i = 0; i < n; i = i + 1) ref[i] = src[i];
            for (i = 1; i < n; i = i + 1) begin
                tmp = ref[i];
                j = i - 1;
                while (j >= 0 && $signed(ref[j]) > $signed(tmp)) begin
                    ref[j + 1] = ref[j];
                    j = j - 1;
                end
                ref[j + 1] = tmp;
            end
        end
    endtask

    task run_case(input [8*24-1:0] name);
        begin
            rst = 1'b1;
            @(posedge clk); @(posedge clk);
            for (k = 0; k < 32; k = k + 1) dut.u_mem.u_ram.mem[k] = 16'hBEEF;   // «мусор»
            dut.u_mem.u_ram.mem[0] = n;
            for (k = 0; k < n; k = k + 1) dut.u_mem.u_ram.mem[k + 1] = src[k];
            make_ref;
            @(negedge clk) rst = 1'b0;
            cycles = 0;
            while (!halted && cycles < 200000) begin
                @(posedge clk);
                cycles = cycles + 1;
            end
            ok = halted;
            for (k = 0; k < n; k = k + 1)
                if (dut.u_mem.u_ram.mem[k + 1] !== ref[k]) ok = 1'b0;
            for (k = n + 1; k < 32; k = k + 1)
                if (dut.u_mem.u_ram.mem[k] !== 16'hBEEF) ok = 1'b0;   // за границей — без изменений
            cases = cases + 1;
            total_cycles = total_cycles + cycles;
            if (ok) $display("  %-22s N=%2d  тактов=%5d  OK", name, n, cycles);
            else begin
                errors = errors + 1;
                $display("  %-22s N=%2d  ОШИБКА", name, n);
                for (k = 0; k < n; k = k + 1)
                    $display("      [%0d] получено %6d  ожидалось %6d", k,
                             $signed(dut.u_mem.u_ram.mem[k + 1]), $signed(ref[k]));
            end
        end
    endtask

    integer r;
    initial begin
        errors = 0; cases = 0; total_cycles = 0; seed = 2026;
        $display("=== tb_sort: прошивка %0s ===", ROM_FILE);
        $dumpfile(VCD_FILE);
        $dumpvars(0, tb_sort);

        // 1. пример из sort.asm (с диаграммами)
        n = 10;
        src[0]=42; src[1]=-7; src[2]=15; src[3]=0; src[4]=99;
        src[5]=3; src[6]=-120; src[7]=15; src[8]=8; src[9]=1;
        run_case("example (sort.asm)");
        $dumpoff;

        // 2. уже отсортирован
        for (i = 0; i < 10; i = i + 1) src[i] = i * 3;
        run_case("already sorted");
        // 3. обратный порядок
        for (i = 0; i < 10; i = i + 1) src[i] = 100 - i * 7;
        run_case("reversed");
        // 4. все одинаковые
        for (i = 0; i < 10; i = i + 1) src[i] = 16'd5;
        run_case("all equal");
        // 5. экстремальные значения
        src[0]=16'h7FFF; src[1]=16'h8000; src[2]=0; src[3]=16'hFFFF; src[4]=1;
        src[5]=16'h8001; src[6]=16'h7FFE; src[7]=0; src[8]=16'hFFFF; src[9]=16'h8000;
        n = 10; run_case("min/max int16");
        // 6. граничные длины
        n = 0; run_case("empty (N=0)");
        n = 1; src[0] = -5; run_case("single (N=1)");
        n = 2; src[0] = 9; src[1] = -9; run_case("pair (N=2)");
        n = 16; for (i = 0; i < 16; i = i + 1) src[i] = $random(seed) % 1000;
        run_case("random N=16");
        // 7. случайные массивы
        for (r = 0; r < 20; r = r + 1) begin
            n = 10;
            for (i = 0; i < 10; i = i + 1) src[i] = $random(seed);
            run_case("random N=10");
        end

        if (errors == 0) $display("=== РЕЗУЛЬТАТ: PASS (%0d массивов, %0d тактов) ===", cases, total_cycles);
        else             $display("=== РЕЗУЛЬТАТ: FAIL, ошибок: %0d из %0d ===", errors, cases);
        $finish;
    end
endmodule
