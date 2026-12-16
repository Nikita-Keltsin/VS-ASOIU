// ============================================================================
// tb_console.v — интерактивный тестбенч-мост «лицевая панель консоли»
//
//   APP = 0 — игра «Whack-a-Mole»: LED-матрица 4x4 (красный/зелёный),
//             подписи клавиш, счёт, жизни, уровень;
//             THEME = 1 — та же игра в оформлении «Неон-Сити: Облава»
//             (ночной город, окна небоскрёба, награда в $, 256 цветов ANSI);
//   APP = 1 — «Стиральная машина»: барабан (матрица 4x4), светодиоды стадий,
//             7-сегментный индикатор времени, номер программы.
//
//   Протокол (управляется tools/run_console.py):
//     1. Процессор пишет в MMIO FRAME (0xFF06) -> строб frame_strobe.
//     2. Тестбенч рисует панель ANSI-графикой ($write) и печатает служебную
//        строку ##SYNC## с состоянием всех выходов.
//     3. Тестбенч блокирующе читает из stdin 5 байт: 4 шестнадцатеричные
//        цифры маски клавиатуры 4x4 и 1 байт кнопок (0x40 | {MODE,STOP,START}).
//        Первый байт 'Q' — завершение симуляции.
//   Пока тестбенч ждёт ввод, модельное время стоит: темп задаёт мост.
// ============================================================================
`timescale 1ns/1ps

module tb_console;
    parameter ROM_FILE = "build/mole.hex";
    parameter RAM_FILE = "build/mole_data.hex";
    parameter APP      = 0;
    parameter THEME    = 0;          // 0 — классика, 1 — «Неон-Сити» (только игра)

    reg clk = 1'b0;
    reg rst = 1'b1;
    always #5 clk = ~clk;

    reg  [15:0] keys = 16'h0000;
    reg  [7:0]  btn  = 8'h00;
    wire [15:0] led_r, led_g, seg, score, status, level, lives;
    wire [27:0] seg7;
    wire [7:0]  leds;
    wire        frame, halted;

    soc_top #(.ROM_FILE(ROM_FILE), .ROM_BIN(0), .RAM_FILE(RAM_FILE)) dut (
        .clk(clk), .rst(rst), .keys(keys), .btn(btn),
        .led_r(led_r), .led_g(led_g), .leds(leds), .seg(seg), .seg7(seg7),
        .frame_strobe(frame), .score(score), .status(status),
        .level(level), .lives(lives), .halted(halted)
    );

    integer c, i, r, col, d;
    integer frames = 0;
    integer cyc = 0, last_cyc = 0;
    reg [15:0] kin;
    reg [6:0]  sg;

    always @(posedge clk) cyc = cyc + 1;

    initial begin
        $write("\033[2J\033[?25l");
        if ($test$plusargs("vcd")) begin
            $dumpfile("build/tb_console.vcd");
            $dumpvars(0, tb_console);
        end
        repeat (3) @(posedge clk);
        @(negedge clk) rst = 1'b0;
    end

    function [3:0] hexval;
        input [7:0] ch;
        begin
            if (ch >= "0" && ch <= "9")      hexval = ch - "0";
            else if (ch >= "A" && ch <= "F") hexval = ch - "A" + 10;
            else if (ch >= "a" && ch <= "f") hexval = ch - "a" + 10;
            else                             hexval = 4'd0;
        end
    endfunction

    // ---------------------------------------------------------- клетка 4x4
    task draw_cell(input integer idx);
        begin
            if (led_r[idx] && led_g[idx]) $write(" \033[1;93m(●)\033[0m ");
            else if (led_r[idx])          $write(" \033[1;91m(●)\033[0m ");
            else if (led_g[idx])          $write(" \033[1;92m(●)\033[0m ");
            else                          $write(" \033[2;37m( )\033[0m ");
        end
    endtask

    task draw_label(input integer idx);
        begin
            case (idx)
                0: $write("  1  ");  1: $write("  2  ");  2: $write("  3  ");  3: $write("  4  ");
                4: $write("  Q  ");  5: $write("  W  ");  6: $write("  E  ");  7: $write("  R  ");
                8: $write("  A  ");  9: $write("  S  "); 10: $write("  D  "); 11: $write("  F  ");
               12: $write("  Z  "); 13: $write("  X  "); 14: $write("  C  "); 15: $write("  V  ");
            endcase
        end
    endtask

    // светодиод: кириллица печатается только литералами (без строковых регистров)
    task draw_led(input integer n);
        begin
            if ((n == 5 ? leds[5] : n == 4 ? leds[4] : leds[n]))
                $write("  \033[1;%0dm●\033[0m ", n == 5 ? 91 : n == 4 ? 92 : 94);
            else
                $write("  \033[2m○\033[0m ");
            case (n)
                0: $write("Набор воды ");
                1: $write("Стирка     ");
                2: $write("Слив       ");
                3: $write("Отжим      ");
                4: $write("Готово     ");
                5: $write("Замок двери");
                default: ;
            endcase
        end
    endtask

    // ---------------------------------------------------------- 7 сегментов
    // три строки ASCII на разряд: " _ " / "|_|" / "|_|"
    task seg_row(input integer row);
        begin
            $write("   ");
            for (d = 3; d >= 0; d = d - 1) begin
                sg = seg7[d*7 +: 7];            // {g,f,e,d,c,b,a}
                if (row == 0)
                    $write(" %s  ", sg[0] ? "_" : " ");
                else if (row == 1)
                    $write("%s%s%s ", sg[5] ? "|" : " ", sg[6] ? "_" : " ", sg[1] ? "|" : " ");
                else
                    $write("%s%s%s ", sg[4] ? "|" : " ", sg[3] ? "_" : " ", sg[2] ? "|" : " ");
                if (d == 2) begin
                    if (row == 0) $write("  "); else $write("• ");    // двоеточие ММ:СС
                end
            end
            $write("\033[K\n");
        end
    endtask


    // ================================================== тема «Неон-Сити: Облава»
    // Цвета — палитра xterm-256: \033[38;5;N m — текст, \033[48;5;N m — фон.
    // Поле 4x4 — окна небоскрёба; крот — бандит в окне, попадание — награда.
    task city_sky(input integer row);
        integer k;
        begin
            $write("   ");
            for (k = 0; k < 8; k = k + 1) begin
                if (row == 0)
                    case (k)
                        0: $write("\033[48;5;17m");  1: $write("\033[48;5;54m");
                        2: $write("\033[48;5;90m");  3: $write("\033[48;5;126m");
                        4: $write("\033[48;5;162m"); 5: $write("\033[48;5;198m");
                        6: $write("\033[48;5;204m"); default: $write("\033[48;5;210m");
                    endcase
                else
                    case (k)
                        0: $write("\033[48;5;54m");  1: $write("\033[48;5;90m");
                        2: $write("\033[48;5;126m"); 3: $write("\033[48;5;162m");
                        4: $write("\033[48;5;198m"); 5: $write("\033[48;5;204m");
                        6: $write("\033[48;5;209m"); default: $write("\033[48;5;215m");
                    endcase
                $write("\033[38;5;233m");
                if (row == 0)
                    case (k)
                        0: $write("     ▖ ");   1: $write("       ");
                        2: $write("  ▗    ");   3: $write("       ");
                        4: $write("    ▄  ");   5: $write("       ");
                        6: $write(" ▗▖    ");   default: $write("    ▖  ");
                    endcase
                else
                    case (k)
                        0: $write("▂▃▃▆▆▂█");   1: $write("▇▇▂▃▆▆▂");
                        2: $write("▁█▃▃▅▁▂");   3: $write("▆▆▇▂▂█▃");
                        4: $write("▃▅█▁▇▇▂");   5: $write("█▂▃▆▆▁▅");
                        6: $write("██▂▇▃▃▆");   default: $write("▂▆▆▁▂▅▁");
                    endcase
            end
            $write("\033[0m\033[K\n");
        end
    endtask

    // фасад: ряд окон (line 0 — содержимое, line 1 — подпись клавиши)
    task city_window(input integer idx, input integer line);
        begin
            if (status[0] && led_r[idx])                    // конец игры: сирена
                $write("\033[48;5;160m\033[1;38;5;231m");
            else if (led_g[idx])                            // попадание
                $write("\033[48;5;35m\033[1;38;5;231m");
            else if (led_r[idx])                            // бандит в окне
                $write("\033[48;5;214m\033[1;38;5;16m");
            else                                            // тёмное окно
                $write("\033[48;5;17m\033[38;5;61m");
            if (line == 0) begin
                if (status[0] && led_r[idx]) $write("  ✖✖✖  ");
                else if (led_g[idx])         $write(" +$100 ");
                else if (led_r[idx])         $write(" (■_■) ");
                else                         $write("       ");
            end else begin
                $write("\033[22m");
                case (idx)
                    0: $write("   1   ");  1: $write("   2   ");  2: $write("   3   ");  3: $write("   4   ");
                    4: $write("   Q   ");  5: $write("   W   ");  6: $write("   E   ");  7: $write("   R   ");
                    8: $write("   A   ");  9: $write("   S   "); 10: $write("   D   "); 11: $write("   F   ");
                   12: $write("   Z   "); 13: $write("   X   "); 14: $write("   C   "); 15: $write("   V   ");
                endcase
            end
            $write("\033[0m");
        end
    endtask

    task city_wall(input integer w);     // кусок стены здания
        integer k;
        begin
            $write("\033[48;5;236m\033[38;5;239m");
            for (k = 0; k < w; k = k + 1) $write(" ");
            $write("\033[0m");
        end
    endtask

    task draw_city;
        integer ln;
        begin
            city_sky(0); city_sky(1);
            $write("\n          \033[1;3;38;5;213mН Е О Н - С И Т И\033[0m  \033[1;38;5;51m·  О Б Л А В А\033[0m\033[K\n\n");
            // крыша
            $write("            "); city_wall(38); $write("\033[K\n");
            for (r = 0; r < 4; r = r + 1) begin
                for (ln = 0; ln < 2; ln = ln + 1) begin
                    $write("            "); city_wall(2);
                    for (col = 0; col < 4; col = col + 1) begin
                        city_window(r*4 + col, ln); city_wall(2);
                    end
                    $write("\033[K\n");
                end
                $write("            "); city_wall(38); $write("\033[K\n");
            end
            // улица
            $write("   \033[38;5;240m▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀\033[0m\033[K\n\n");
            // HUD
            $write("   \033[1;38;5;46m$ %07d\033[0m", score * 100);
            $write("     \033[38;5;250mЗДОРОВЬЕ\033[0m ");
            for (i = 0; i < 5; i = i + 1)
                if (i < lives) $write("\033[38;5;196m▰\033[0m"); else $write("\033[38;5;238m▱\033[0m");
            $write("     \033[38;5;250mРАЙОН\033[0m \033[1;38;5;51m");
            case (level)
                1: $write("Окраина");     2: $write("Порт");
                3: $write("Даунтаун");    4: $write("Казино");
                default: $write("Небоскрёбы");
            endcase
            $write("\033[0m\033[K\n\n");
            if (status[0]) begin
                $write("   \033[48;5;160m\033[1;38;5;231m        БАНДА УШЛА  ·  НАГРАДА: $ %0d        \033[0m\033[K\n", score * 100);
                $write("   \033[38;5;245mПРОБЕЛ — новая облава,  Esc — выход\033[0m\033[K\n");
            end else begin
                $write("   \033[38;5;245mЛови бандитов в окнах, пока не скрылись:\033[0m\033[K\n");
                $write("   \033[38;5;245m1234 / QWER / ASDF / ZXCV,  Esc — выход\033[0m\033[K\n");
            end
        end
    endtask

    // ---------------------------------------------------------- экран
    task draw;
        begin
            $write("\033[H\n");
            if (APP == 0 && THEME == 1) begin
                draw_city;
            end else if (APP == 0) begin
                $write("   \033[1mWAM-16 CONSOLE\033[0m  ·  «Ударь крота»\033[K\n\n");
                for (r = 0; r < 4; r = r + 1) begin
                    $write("   ");
                    for (col = 0; col < 4; col = col + 1) draw_cell(r*4 + col);
                    $write("\033[K\n   \033[2m");
                    for (col = 0; col < 4; col = col + 1) draw_label(r*4 + col);
                    $write("\033[0m\033[K\n");
                end
                $write("\n   СЧЁТ: %4d    УРОВЕНЬ: %0d    ЖИЗНИ: ", score, level);
                for (i = 0; i < 5; i = i + 1)
                    if (i < lives) $write("\033[1;91m♥\033[0m"); else $write("\033[2m♡\033[0m");
                $write("\033[K\n");
                if (status[0])
                    $write("   \033[1;93m*** ИГРА ОКОНЧЕНА! ПРОБЕЛ — новая игра ***\033[0m\033[K\n");
                else
                    $write("   \033[2mбей кротов клавишами 1234 / QWER / ASDF / ZXCV,  Esc — выход\033[0m\033[K\n");
            end else begin
                $write("   \033[1mWAM-16 CONSOLE\033[0m  ·  «Стиральная машина»\033[K\n\n");
                $write("   Программа: %0d — ", level);
                if (level == 1)      $write("Быстрая (16 с)");
                else if (level == 2) $write("Обычная (27 с)");
                else                 $write("Интенсивная (43 с)");
                $write("\033[K\n\n");
                for (r = 0; r < 4; r = r + 1) begin
                    $write("   ");
                    for (col = 0; col < 4; col = col + 1) draw_cell(r*4 + col);
                    case (r)
                        0: begin draw_led(0); draw_led(1); end
                        1: begin draw_led(2); draw_led(3); end
                        2: begin draw_led(5); draw_led(4); end
                        default: ;
                    endcase
                    $write("\033[K\n");
                end
                $write("\n");
                seg_row(0); seg_row(1); seg_row(2);
                $write("\n   Состояние: ");
                if (status[0])      $write("\033[1;92mГОТОВО\033[0m");
                else if (status[1]) $write("\033[1;93mПАУЗА\033[0m");
                else if (leds[5])   $write("\033[1mРАБОТА\033[0m");
                else                $write("ОЖИДАНИЕ");
                $write("\033[K\n");
                $write("   \033[2mПробел — старт/пауза, M — программа, P — стоп, Esc — выход\033[0m\033[K\n");
            end
            $write("   \033[2mкадр %0d, тактов на кадр: %0d\033[0m\033[K\n", frames, cyc - last_cyc);
            $write("##SYNC## %04h %04h %02h %04h %0d %0d %0d %0d %0d\n",
                   led_r, led_g, leds, seg, score, status, level, lives, cyc - last_cyc);
            $fflush;
        end
    endtask

    // ---------------------------------------------------------- мост
    always @(posedge clk) begin
        if (frame) begin
            frames = frames + 1;
            draw;
            last_cyc = cyc;
            c = $fgetc(32'h8000_0000);
            if (c == -1 || c == "Q") begin
                $write("\033[?25h\n   Симуляция завершена: %0d кадров, %0d тактов.\n", frames, cyc);
                $fflush;
                $finish;
            end
            kin[15:12] = hexval(c[7:0]);
            kin[11:8]  = hexval($fgetc(32'h8000_0000));
            kin[7:4]   = hexval($fgetc(32'h8000_0000));
            kin[3:0]   = hexval($fgetc(32'h8000_0000));
            c = $fgetc(32'h8000_0000);
            keys <= kin;
            btn  <= c[7:0] & 8'h07;
        end
        if (halted) begin
            $write("\033[?25h\n   Процессор остановлен (HALT).\n");
            $finish;
        end
    end
endmodule
