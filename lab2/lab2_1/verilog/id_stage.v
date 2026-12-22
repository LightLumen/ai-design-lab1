`timescale 1ns/100ps
`default_nettype none

`include "sys_defs.vh"

// Sources are qualified separately from the register fields: e.g. STQ
// reads Ra for store data, while LDQ writes Ra and does not read it.
module id_stage (
    input wire clock,
    input wire reset,
    input wire [31:0] if_id_IR,
    input wire if_id_valid_inst,
    input wire wb_reg_wr_en_out,
    input wire [4:0] wb_reg_wr_idx_out,
    input wire [63:0] wb_reg_wr_data_out,
    output wire [63:0] id_ra_value_out,
    output wire [63:0] id_rb_value_out,
    output reg [1:0] id_opa_select_out,
    output reg [1:0] id_opb_select_out,
    output reg [4:0] id_dest_reg_idx_out,
    output reg [4:0] id_alu_func_out,
    output reg id_rd_mem_out,
    output reg id_wr_mem_out,
    output wire id_ldl_mem_out,
    output wire id_stc_mem_out,
    output reg id_cond_branch_out,
    output reg id_uncond_branch_out,
    output reg id_halt_out,
    output wire id_cpuid_out,
    output reg id_illegal_out,
    output wire id_valid_inst_out,
    output reg id_use_ra_out,
    output reg id_use_rb_out
);

    wire [5:0] opcode = if_id_IR[31:26];
    wire [4:0] ra = if_id_IR[25:21];
    wire [4:0] rb = if_id_IR[20:16];
    wire [4:0] rc = if_id_IR[4:0];
    wire literal = if_id_IR[12];
    wire [6:0] func = if_id_IR[11:5];

    // The supplied register file bypasses simultaneous WB writes to ID.
    regfile registers (
        .rda_idx(ra), .rda_out(id_ra_value_out),
        .rdb_idx(rb), .rdb_out(id_rb_value_out),
        .wr_idx(wb_reg_wr_idx_out), .wr_data(wb_reg_wr_data_out),
        .wr_en(!reset && wb_reg_wr_en_out && wb_reg_wr_idx_out != `ZERO_REG),
        .wr_clk(clock)
    );

    assign id_valid_inst_out = if_id_valid_inst;
    // No locked loads, conditional stores or CPU ID in the teaching subset.
    assign id_ldl_mem_out = 1'b0;
    assign id_stc_mem_out = 1'b0;
    assign id_cpuid_out = 1'b0;

    always @* begin
        id_opa_select_out = `ALU_OPA_IS_REGA;
        id_opb_select_out = `ALU_OPB_IS_REGB;
        id_dest_reg_idx_out = `ZERO_REG;
        id_alu_func_out = `ALU_ADDQ;
        id_rd_mem_out = 1'b0;
        id_wr_mem_out = 1'b0;
        id_cond_branch_out = 1'b0;
        id_uncond_branch_out = 1'b0;
        id_halt_out = 1'b0;
        id_illegal_out = 1'b0;
        id_use_ra_out = 1'b0;
        id_use_rb_out = 1'b0;
        if (if_id_valid_inst) begin
            case (opcode)
                `PAL_INST: begin
                    id_halt_out = if_id_IR[25:0] == `PAL_HALT;
                    id_illegal_out = !id_halt_out;
                end
                `LDA_INST, `LDQ_INST, `STQ_INST: begin
                    id_opa_select_out = `ALU_OPA_IS_MEM_DISP;
                    id_rd_mem_out = opcode == `LDQ_INST;
                    id_wr_mem_out = opcode == `STQ_INST;
                    id_use_ra_out = id_wr_mem_out;
                    id_use_rb_out = 1'b1;
                    id_dest_reg_idx_out = id_wr_mem_out ? `ZERO_REG : ra;
                end
                `INTA_GRP, `INTL_GRP, `INTS_GRP, `INTM_GRP: begin
                    // A function field alone is ambiguous across opcode groups.
                    case ({opcode, func})
                        {`INTA_GRP, `ADDQ_INST}:   id_alu_func_out = `ALU_ADDQ;
                        {`INTA_GRP, `SUBQ_INST}:   id_alu_func_out = `ALU_SUBQ;
                        {`INTA_GRP, `CMPEQ_INST}:  id_alu_func_out = `ALU_CMPEQ;
                        {`INTA_GRP, `CMPLT_INST}:  id_alu_func_out = `ALU_CMPLT;
                        {`INTA_GRP, `CMPLE_INST}:  id_alu_func_out = `ALU_CMPLE;
                        {`INTA_GRP, `CMPULT_INST}: id_alu_func_out = `ALU_CMPULT;
                        {`INTA_GRP, `CMPULE_INST}: id_alu_func_out = `ALU_CMPULE;
                        {`INTL_GRP, `AND_INST}:    id_alu_func_out = `ALU_AND;
                        {`INTL_GRP, `BIC_INST}:    id_alu_func_out = `ALU_BIC;
                        {`INTL_GRP, `BIS_INST}:    id_alu_func_out = `ALU_BIS;
                        {`INTL_GRP, `ORNOT_INST}:  id_alu_func_out = `ALU_ORNOT;
                        {`INTL_GRP, `XOR_INST}:    id_alu_func_out = `ALU_XOR;
                        {`INTL_GRP, `EQV_INST}:    id_alu_func_out = `ALU_EQV;
                        {`INTS_GRP, `SRL_INST}:    id_alu_func_out = `ALU_SRL;
                        {`INTS_GRP, `SLL_INST}:    id_alu_func_out = `ALU_SLL;
                        {`INTS_GRP, `SRA_INST}:    id_alu_func_out = `ALU_SRA;
                        {`INTM_GRP, `MULQ_INST}:   id_alu_func_out = `ALU_MULQ;
                        default: id_illegal_out = 1'b1;
                    endcase
                    if (!id_illegal_out) begin
                        id_use_ra_out = 1'b1;
                        id_use_rb_out = !literal;
                        id_opb_select_out = literal ? `ALU_OPB_IS_ALU_IMM : `ALU_OPB_IS_REGB;
                        id_dest_reg_idx_out = rc;
                    end
                end
                `JSR_GRP: begin
                    // JMP, JSR, RET and JSR_COROUTINE share the same target rules.
                    id_use_rb_out = 1'b1;
                    id_opa_select_out = `ALU_OPA_IS_NOT3;
                    id_alu_func_out = `ALU_AND;
                    id_dest_reg_idx_out = ra;
                    id_uncond_branch_out = 1'b1;
                end
                `BR_INST, `BSR_INST, `BLBC_INST, `BEQ_INST, `BLT_INST,
                `BLE_INST, `BLBS_INST, `BNE_INST, `BGE_INST, `BGT_INST: begin
                    id_opa_select_out = `ALU_OPA_IS_NPC;
                    id_opb_select_out = `ALU_OPB_IS_BR_DISP;
                    id_uncond_branch_out = opcode == `BR_INST || opcode == `BSR_INST;
                    id_cond_branch_out = !id_uncond_branch_out;
                    id_use_ra_out = id_cond_branch_out;
                    if (id_uncond_branch_out)
                        id_dest_reg_idx_out = ra;
                end
                default: id_illegal_out = 1'b1;
            endcase
        end
    end

endmodule

`default_nettype wire
