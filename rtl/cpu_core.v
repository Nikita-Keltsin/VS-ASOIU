// ============================================================================
// cpu_core.v — процессорное ядро WAM-16 (многотактная микроархитектура)
//   Состав: Program_Counter, Control_Unit (FSM), Register_File, ALU, LFSR,
//   регистры-защёлки IR, A, B, ALUOut, FLAGS.
//   Гарвардская архитектура: отдельные шины команд (ROM) и данных.
// ============================================================================
`timescale 1ns/1ps
`include "defines.vh"

module cpu_core (
    input  wire        clk,
    input  wire        rst,
    // шина команд
    output wire [15:0] imem_addr,
    input  wire [31:0] imem_data,
    // шина данных
    output wire [15:0] dmem_addr,
    output wire [15:0] dmem_wd,
    output wire        dmem_we,
    output wire        dmem_re,
    input  wire [15:0] dmem_rd,
    // ускоритель TIMER_TICK (банк таймеров в подсистеме памяти)
    output wire        tt_tick,
    input  wire [15:0] tt_expired,
    // состояние
    output wire        halted,
    output wire [15:0] pc_out
);
    // ---------------- внутренние регистры тракта данных ---------------------
    /* verilator lint_off UNUSEDSIGNAL */
    reg  [31:0] ir;                 // поля RS/RT читаются из ROM на стадии DECODE
    reg  [15:0] a_reg, b_reg, aluout;
    reg         z_f, n_f, c_f, v_f;

    // поля команды
    wire [7:0]  opcode = ir[31:24];
    wire [3:0]  rd_f   = ir[23:20];
    wire [15:0] imm16  = ir[15:0];

    // ---------------- сигналы управления ------------------------------------
    wire [2:0] state;               // состояние УУ — для временных диаграмм
    /* verilator lint_on UNUSEDSIGNAL */
    wire pc_inc, pc_load, pc_sel_reg, ir_load, ab_load;
    wire [3:0] alu_op;
    wire [1:0] alu_b_sel;
    wire aluout_load, flags_load;
    wire [1:0] aluout_sel;
    wire mem_re, mem_we, rf_we, wb_mem, wa_link;

    control_unit u_cu (
        .clk(clk), .rst(rst), .opcode(opcode),
        .zf(z_f), .nf(n_f), .cf(c_f), .vf(v_f),
        .state(state),
        .pc_inc(pc_inc), .pc_load(pc_load), .pc_sel_reg(pc_sel_reg),
        .ir_load(ir_load), .ab_load(ab_load),
        .alu_op(alu_op), .alu_b_sel(alu_b_sel),
        .aluout_load(aluout_load), .aluout_sel(aluout_sel),
        .flags_load(flags_load),
        .mem_re(mem_re), .mem_we(mem_we),
        .rf_we(rf_we), .wb_mem(wb_mem), .wa_link(wa_link),
        .tt_tick(tt_tick),
        .halted(halted)
    );

    // ---------------- счётчик команд ----------------------------------------
    wire [15:0] pc;
    program_counter u_pc (
        .clk(clk), .rst(rst),
        .inc(pc_inc), .load(pc_load),
        .d(pc_sel_reg ? a_reg : imm16),
        .pc(pc)
    );
    assign imem_addr = pc;
    assign pc_out    = pc;

    // ---------------- регистровый файл --------------------------------------
    // На стадии DECODE адреса берутся прямо из выхода ROM (IR ещё не загружен).
    // Для SW второй порт читает RD (регистр с сохраняемыми данными).
    wire [7:0]  dec_op = imem_data[31:24];
    wire [3:0]  ra1    = imem_data[19:16];
    wire [3:0]  ra2    = (dec_op == `OP_SW) ? imem_data[23:20] : imem_data[15:12];
    wire [15:0] rf_rd1, rf_rd2;
    wire [15:0] wb_data = wb_mem ? dmem_rd : aluout;

    register_file u_rf (
        .clk(clk), .rst(rst),
        .we(rf_we),
        .ra1(ra1), .ra2(ra2),
        .wa(wa_link ? 4'd15 : rd_f),
        .wd(wb_data),
        .rd1(rf_rd1), .rd2(rf_rd2)
    );

    // ---------------- АЛУ ---------------------------------------------------
    wire [15:0] alu_y;
    wire alu_z, alu_n, alu_c, alu_v;
    alu u_alu (
        .a(a_reg),
        .b(alu_b_sel == `B_IMM ? imm16 :
           alu_b_sel == `B_TT  ? tt_expired : b_reg),
        .op(alu_op),
        .y(alu_y),
        .zf(alu_z), .nf(alu_n), .cf(alu_c), .vf(alu_v)
    );

    // ---------------- аппаратный ГПСЧ (кастомная RND) -----------------------
    wire [15:0] rnd;
    lfsr u_lfsr (.clk(clk), .rst(rst), .q(rnd));

    // ---------------- регистры-защёлки --------------------------------------
    always @(posedge clk) begin
        if (rst) begin
            ir     <= 32'h0000_0000;
            a_reg  <= 16'd0;
            b_reg  <= 16'd0;
            aluout <= 16'd0;
            {z_f, n_f, c_f, v_f} <= 4'b0000;
        end else begin
            if (ir_load) ir <= imem_data;
            if (ab_load) begin
                a_reg <= rf_rd1;
                b_reg <= rf_rd2;
            end
            if (aluout_load) begin
                case (aluout_sel)
                    `AO_PC:   aluout <= pc;
                    `AO_LFSR: aluout <= rnd;
                    default:  aluout <= alu_y;
                endcase
            end
            if (flags_load)
                {z_f, n_f, c_f, v_f} <= {alu_z, alu_n, alu_c, alu_v};
        end
    end

    // ---------------- шина данных -------------------------------------------
    assign dmem_addr = aluout;
    assign dmem_wd   = b_reg;
    assign dmem_we   = mem_we;
    assign dmem_re   = mem_re;

endmodule
