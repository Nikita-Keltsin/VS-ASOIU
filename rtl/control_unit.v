// ============================================================================
// control_unit.v — устройство управления (конечный автомат Мура)
//
//   FETCH  -> DECODE -> EXEC -> [MEM] -> [WB] -> FETCH
//
//   FETCH : чтение ROM по PC (синхронное), PC <= PC + 1
//   DECODE: IR <= команда, A/B <= регистры-источники
//   EXEC  : вычисление в АЛУ, обновление флагов, переходы,
//           TIMER_TICK — строб декремента банка таймеров
//   MEM   : LW — чтение памяти, SW — запись памяти
//   WB    : запись результата в регистровый файл
//   HALT  : останов до сброса
//
// Число тактов: ALU/I-тип, TIMER_TICK, RND, CALL — 4; LW — 5; SW — 4;
//               CMP/CMPI, JMP, Bxx, JR, NOP — 3.
// ============================================================================
`timescale 1ns/1ps
`include "defines.vh"

module control_unit (
    input  wire       clk,
    input  wire       rst,
    input  wire [7:0] opcode,      // IR[31:24]
    input  wire       zf, nf, cf, vf,  // текущие флаги
    output reg  [2:0] state,
    // управление PC / IR / регистрами-защёлками
    output reg        pc_inc,
    output reg        pc_load,
    output reg        pc_sel_reg,  // 0: PC <= IMM16, 1: PC <= A (JR)
    output reg        ir_load,
    output reg        ab_load,
    // управление АЛУ
    output reg  [3:0] alu_op,
    output reg  [1:0] alu_b_sel,   // B_REG / B_IMM / B_TT
    output reg        aluout_load,
    output reg  [1:0] aluout_sel,  // ALU / PC (для CALL) / LFSR (для RND)
    output reg        flags_load,
    // управление памятью и записью результата
    output reg        mem_re,
    output reg        mem_we,
    output reg        rf_we,
    output reg        wb_mem,      // 1: данные из памяти (LW)
    output reg        wa_link,     // 1: адрес записи = R15 (CALL)
    output reg        tt_tick,     // строб декремента таймеров (TIMER_TICK)
    output wire       halted
);
    reg [2:0] next_state;

    // ---------------- классификация команды --------------------------------
    wire is_rtype  = (opcode >= `OP_ADD)  && (opcode <= `OP_CMP);
    wire is_itype  = (opcode >= `OP_ADDI) && (opcode <= `OP_CMPI);
    wire is_cmp    = (opcode == `OP_CMP)  || (opcode == `OP_CMPI);
    wire is_branch = (opcode >= `OP_JMP)  && (opcode <= `OP_BGEU);
    wire is_mem    = (opcode == `OP_LW)   || (opcode == `OP_SW);

    // ---------------- условие перехода --------------------------------------
    reg take;
    always @(*) begin
        case (opcode)
            `OP_JMP:  take = 1'b1;
            `OP_BEQ:  take = zf;
            `OP_BNE:  take = ~zf;
            `OP_BLT:  take = nf ^ vf;          // знаковое «меньше»
            `OP_BGE:  take = ~(nf ^ vf);
            `OP_BLTU: take = cf;               // беззнаковое «меньше» (заём)
            `OP_BGEU: take = ~cf;
            default:  take = 1'b0;
        endcase
    end

    // ---------------- код операции АЛУ --------------------------------------
    always @(*) begin
        case (opcode)
            `OP_ADD,  `OP_ADDI, `OP_LW, `OP_SW: alu_op = `ALU_ADD;
            `OP_SUB,  `OP_CMP,  `OP_CMPI:       alu_op = `ALU_SUB;
            `OP_AND,  `OP_ANDI:                 alu_op = `ALU_AND;
            `OP_OR,   `OP_ORI:                  alu_op = `ALU_OR;
            `OP_XOR,  `OP_XORI:                 alu_op = `ALU_XOR;
            `OP_NOT:                            alu_op = `ALU_NOT;
            `OP_SHL,  `OP_SHLI:                 alu_op = `ALU_SHL;
            `OP_SHR,  `OP_SHRI:                 alu_op = `ALU_SHR;
            default:                            alu_op = `ALU_PASSB;
        endcase
    end

    // ---------------- регистр состояния -------------------------------------
    always @(posedge clk) begin
        if (rst) state <= `S_FETCH;
        else     state <= next_state;
    end

    // ---------------- выходы и следующее состояние --------------------------
    always @(*) begin
        // значения по умолчанию
        next_state  = `S_FETCH;
        pc_inc      = 1'b0;
        pc_load     = 1'b0;
        pc_sel_reg  = 1'b0;
        ir_load     = 1'b0;
        ab_load     = 1'b0;
        alu_b_sel   = `B_REG;
        aluout_load = 1'b0;
        aluout_sel  = `AO_ALU;
        flags_load  = 1'b0;
        mem_re      = 1'b0;
        mem_we      = 1'b0;
        rf_we       = 1'b0;
        wb_mem      = 1'b0;
        wa_link     = 1'b0;
        tt_tick     = 1'b0;

        case (state)
            `S_FETCH: begin
                pc_inc     = 1'b1;
                next_state = `S_DECODE;
            end

            `S_DECODE: begin
                ir_load    = 1'b1;
                ab_load    = 1'b1;
                next_state = `S_EXEC;
            end

            `S_EXEC: begin
                alu_b_sel   = (is_itype || is_mem)     ? `B_IMM :
                              (opcode == `OP_TTICK)    ? `B_TT  : `B_REG;
                aluout_load = 1'b1;
                flags_load  = is_rtype || is_itype || (opcode == `OP_TTICK);
                if (is_rtype || is_itype) begin
                    next_state = is_cmp ? `S_FETCH : `S_WB;
                end else if (is_mem) begin
                    next_state = `S_MEM;
                end else if (is_branch) begin
                    pc_load    = take;
                    next_state = `S_FETCH;
                end else begin
                    case (opcode)
                        `OP_CALL: begin
                            aluout_sel = `AO_PC;   // адрес возврата = PC+1
                            pc_load    = 1'b1;
                            next_state = `S_WB;
                        end
                        `OP_JR: begin
                            pc_sel_reg = 1'b1;
                            pc_load    = 1'b1;
                            next_state = `S_FETCH;
                        end
                        `OP_TTICK: begin
                            tt_tick    = 1'b1;     // все 16 таймеров: t <= t - 1
                            next_state = `S_WB;    // rd <= маска истёкших
                        end
                        `OP_RND: begin
                            aluout_sel = `AO_LFSR;
                            next_state = `S_WB;
                        end
                        `OP_HALT:   next_state = `S_HALT;
                        default:    next_state = `S_FETCH; // NOP и неизвестные
                    endcase
                end
            end

            `S_MEM: begin
                if (opcode == `OP_LW) begin
                    mem_re     = 1'b1;
                    next_state = `S_WB;
                end else begin
                    mem_we     = 1'b1;
                    next_state = `S_FETCH;
                end
            end

            `S_WB: begin
                rf_we      = 1'b1;
                wb_mem     = (opcode == `OP_LW);
                wa_link    = (opcode == `OP_CALL);
                next_state = `S_FETCH;
            end

            `S_HALT: next_state = `S_HALT;

            default: next_state = `S_FETCH;
        endcase
    end

    assign halted = (state == `S_HALT);

endmodule
