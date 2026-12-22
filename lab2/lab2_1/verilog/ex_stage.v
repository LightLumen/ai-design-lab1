`timescale 1ns/100ps
`default_nettype none

`include "sys_defs.vh"

// Combinational execution. The pipeline registers operands and results.
module ex_stage #(
    parameter PARALLEL_MUL = 1
) (
    input wire clock,
    input wire reset,
    input wire [63:0] id_ex_NPC,
    input wire [31:0] id_ex_IR,
    input wire [63:0] id_ex_rega,
    input wire [63:0] id_ex_regb,
    input wire [1:0] id_ex_opa_select,
    input wire [1:0] id_ex_opb_select,
    input wire [4:0] id_ex_alu_func,
    input wire id_ex_cond_branch,
    input wire id_ex_uncond_branch,
    output reg [63:0] ex_alu_result_out,
    output wire ex_take_branch_out
);

    reg [63:0] a, b;
    always @* begin
        case (id_ex_opa_select)
            `ALU_OPA_IS_MEM_DISP: a = {{48{id_ex_IR[15]}}, id_ex_IR[15:0]};
            `ALU_OPA_IS_NPC:      a = id_ex_NPC;
            `ALU_OPA_IS_NOT3:     a = ~64'd3;
            default:              a = id_ex_rega;
        endcase
        case (id_ex_opb_select)
            `ALU_OPB_IS_ALU_IMM: b = {56'd0, id_ex_IR[20:13]};
            `ALU_OPB_IS_BR_DISP: b = {{41{id_ex_IR[20]}}, id_ex_IR[20:0], 2'b00};
            default:             b = id_ex_regb;
        endcase
    end

    // Keeping the low 64 bits makes signed and unsigned MULQ equivalent.
    // The alternative iterative unit lives in the pipeline controller.
    wire [63:0] product = PARALLEL_MUL ? a * b : 64'd0;
    wire same = a == b;
    wire unsigned_lt = a < b;
    wire signed_lt = (a[63] != b[63]) ? a[63] : unsigned_lt;

    always @* begin
        case (id_ex_alu_func)
            `ALU_ADDQ:   ex_alu_result_out = a + b;
            `ALU_SUBQ:   ex_alu_result_out = a - b;
            `ALU_AND:    ex_alu_result_out = a & b;
            `ALU_BIC:    ex_alu_result_out = a & ~b;
            `ALU_BIS:    ex_alu_result_out = a | b;
            `ALU_ORNOT:  ex_alu_result_out = a | ~b;
            `ALU_XOR:    ex_alu_result_out = a ^ b;
            `ALU_EQV:    ex_alu_result_out = ~(a ^ b);
            `ALU_SRL:    ex_alu_result_out = a >> b[5:0];
            `ALU_SLL:    ex_alu_result_out = a << b[5:0];
            `ALU_SRA:    ex_alu_result_out = $signed(a) >>> b[5:0];
            `ALU_MULQ:   ex_alu_result_out = product;
            `ALU_CMPEQ:  ex_alu_result_out = {63'd0, same};
            `ALU_CMPLT:  ex_alu_result_out = {63'd0, signed_lt};
            `ALU_CMPLE:  ex_alu_result_out = {63'd0, signed_lt | same};
            `ALU_CMPULT: ex_alu_result_out = {63'd0, unsigned_lt};
            `ALU_CMPULE: ex_alu_result_out = {63'd0, unsigned_lt | same};
            default:     ex_alu_result_out = 64'd0;
        endcase
    end

    // The upper four integer branch opcodes invert the conditions of
    // BLBC, BEQ, BLT and BLE respectively. The target uses the ALU above.
    reg predicate;
    wire ra_zero = id_ex_rega == 64'd0;
    always @* begin
        case (id_ex_IR[27:26])
            2'd0: predicate = !id_ex_rega[0];
            2'd1: predicate = ra_zero;
            2'd2: predicate = id_ex_rega[63];
            2'd3: predicate = id_ex_rega[63] | ra_zero;
            default: predicate = 1'b0;
        endcase
    end
    assign ex_take_branch_out = id_ex_uncond_branch |
                                (id_ex_cond_branch & (predicate ^ id_ex_IR[28]));

endmodule

`default_nettype wire
