`timescale 1ns/100ps
`default_nettype none

`include "sys_defs.vh"
module pipeline (
    input wire clock,
    input wire reset,
    input wire [3:0] mem2proc_response,
    input wire [63:0] mem2proc_data,
    input wire [3:0] mem2proc_tag,
    output wire [1:0] proc2mem_command,
    output wire [63:0] proc2mem_addr,
    output wire [63:0] proc2mem_data,
    output wire [3:0] pipeline_completed_insts,
    output wire [3:0] pipeline_error_status,
    output wire [63:0] pipeline_commit_wr_data,
    output wire [4:0] pipeline_commit_wr_idx,
    output wire pipeline_commit_wr_en,
    output wire [63:0] pipeline_commit_NPC,
    output wire [63:0] if_NPC_out,
    output wire [31:0] if_IR_out,
    output wire if_valid_inst_out,
    output wire [63:0] if_id_NPC,
    output wire [31:0] if_id_IR,
    output wire if_id_valid_inst,
    output wire [63:0] id_ex_NPC,
    output wire [31:0] id_ex_IR,
    output wire id_ex_valid_inst,
    output wire [63:0] ex_mem_NPC,
    output wire [31:0] ex_mem_IR,
    output wire ex_mem_valid_inst,
    output wire [63:0] mem_wb_NPC,
    output wire [31:0] mem_wb_IR,
    output wire mem_wb_valid_inst
);

    // The four constants select the measured microarchitecture.
    localparam MUL_BITS = 64;
    localparam FORWARD = 1;
    localparam REFILL_BYPASS = 1;
    localparam PREDICT = 1;

    // Pipeline records. A bubble suppresses every side effect; a terminal
    // record drains older instructions but prevents younger ones advancing.
    reg d_valid, d_prediction, d_fault;
    reg [63:0] d_npc;
    reg [31:0] d_ir;
    reg x_valid, x_prediction, x_cond, x_jump, x_read, x_write;
    reg [3:0] x_status;
    reg [63:0] x_npc, x_a, x_b;
    reg [31:0] x_ir;
    reg [1:0] x_sel_a, x_sel_b;
    reg [4:0] x_dest, x_func;
    reg m_valid, m_jump, m_read, m_write;
    reg [3:0] m_status;
    reg [63:0] m_npc, m_value, m_store;
    reg [31:0] m_ir;
    reg [4:0] m_dest;
    reg w_valid, w_jump;
    reg [3:0] w_status;
    reg [63:0] w_npc, w_value;
    reg [31:0] w_ir;
    reg [4:0] w_dest;

    assign {if_id_valid_inst, if_id_NPC, if_id_IR} = {d_valid, d_npc, d_ir};
    assign {id_ex_valid_inst, id_ex_NPC, id_ex_IR} = {x_valid, x_npc, x_ir};
    assign {ex_mem_valid_inst, ex_mem_NPC, ex_mem_IR} = {m_valid, m_npc, m_ir};
    assign {mem_wb_valid_inst, mem_wb_NPC, mem_wb_IR} = {w_valid, w_npc, w_ir};

    wire [63:0] pc, inst_addr, inst_line, cached_line, data_addr, mem_result;
    wire [1:0] inst_cmd, data_cmd;
    wire cache_hit, inst_valid, refill, d_wait, data_fault;
    wire [6:0] rd_index, fill_index;
    wire [21:0] rd_tag, fill_tag;
    wire data_owner = data_cmd != `BUS_NONE;
    wire stopped = w_status != `NO_ERROR;
    wire halt_fetch = stopped || (m_valid && m_status != `NO_ERROR) ||
                      (x_valid && x_status != `NO_ERROR);
    wire issue_fetch = !halt_fetch && inst_addr < `MEM_SIZE_IN_BYTES;
    assign proc2mem_command = reset || stopped ? `BUS_NONE :
                              data_owner ? data_cmd : issue_fetch ? inst_cmd : `BUS_NONE;
    assign proc2mem_addr = data_owner ? data_addr : inst_addr;
    wire [3:0] inst_grant = !data_owner && proc2mem_command == `BUS_LOAD ?
                            mem2proc_response : 4'd0;
    // A tag returned on a redirect may belong to a previously selected line.
    wire fill_match = refill && rd_tag == fill_tag && rd_index == fill_index;
    wire use_fill = REFILL_BYPASS && fill_match;

    icache ic (
        .clock(clock), .reset(reset),
        .Imem2proc_response(inst_grant), .Imem2proc_data(mem2proc_data),
        .Imem2proc_tag(mem2proc_tag), .proc2Icache_addr(pc),
        .cachemem_data(cached_line), .cachemem_valid(cache_hit),
        .proc2Imem_command(inst_cmd), .proc2Imem_addr(inst_addr),
        .Icache_data_out(inst_line), .Icache_valid_out(inst_valid),
        .current_index(rd_index), .current_tag(rd_tag),
        .last_index(fill_index), .last_tag(fill_tag), .data_write_enable(refill)
    );
    cachemem128x64 lines (
        .clock(clock), .reset(reset), .wr1_en(fill_match),
        .wr1_tag(fill_tag), .wr1_idx(fill_index), .wr1_data(mem2proc_data),
        .rd1_tag(rd_tag), .rd1_idx(rd_index), .rd1_data(cached_line),
        .rd1_valid(cache_hit)
    );

    wire advance, redirect, predict_taken, fetch_fault;
    wire [63:0] corrected_pc;
    if_stage #(.PREDICT(PREDICT)) fetch (
        .clock(clock), .reset(reset), .advance(advance),
        .ex_mem_take_branch(redirect), .ex_mem_target_pc(corrected_pc),
        .Imem2proc_data(use_fill ? mem2proc_data : inst_line),
        .Imem_valid(inst_valid || use_fill), .proc2Imem_addr(pc),
        .if_NPC_out(if_NPC_out), .if_IR_out(if_IR_out),
        .if_valid_inst_out(if_valid_inst_out), .predicted_taken(predict_taken),
        .fetch_fault(fetch_fault)
    );

    wire [63:0] reg_a, reg_b;
    wire [1:0] sel_a, sel_b;
    wire [4:0] dest, func;
    wire rd, wr, cond, jump, halt, illegal, uses_a, uses_b;
    id_stage decode (
        .clock(clock), .reset(reset), .if_id_IR(d_ir), .if_id_valid_inst(d_valid),
        .wb_reg_wr_en_out(pipeline_commit_wr_en),
        .wb_reg_wr_idx_out(pipeline_commit_wr_idx),
        .wb_reg_wr_data_out(pipeline_commit_wr_data),
        .id_ra_value_out(reg_a), .id_rb_value_out(reg_b),
        .id_opa_select_out(sel_a), .id_opb_select_out(sel_b),
        .id_dest_reg_idx_out(dest), .id_alu_func_out(func),
        .id_rd_mem_out(rd), .id_wr_mem_out(wr),
        .id_ldl_mem_out(), .id_stc_mem_out(), .id_cpuid_out(),
        .id_cond_branch_out(cond), .id_uncond_branch_out(jump),
        .id_halt_out(halt), .id_illegal_out(illegal), .id_valid_inst_out(),
        .id_use_ra_out(uses_a), .id_use_rb_out(uses_b)
    );

    wire [63:0] alu_value;
    wire taken;
    ex_stage #(.PARALLEL_MUL(MUL_BITS == 64)) execute (
        .clock(clock), .reset(reset), .id_ex_NPC(x_npc), .id_ex_IR(x_ir),
        .id_ex_rega(x_a), .id_ex_regb(x_b),
        .id_ex_opa_select(x_sel_a), .id_ex_opb_select(x_sel_b),
        .id_ex_alu_func(x_func), .id_ex_cond_branch(x_cond),
        .id_ex_uncond_branch(x_jump), .ex_alu_result_out(alu_value),
        .ex_take_branch_out(taken)
    );

    // Digit-serial multiply, least-significant digit first. The last digit
    // forwards directly into MEM. Discarding high bits is exact modulo 2^64.
    wire [63:0] ex_value;
    wire mul_wait;
    generate
        if (MUL_BITS < 64) begin : serial
            localparam STEPS = 64 / MUL_BITS;
            reg [$clog2(STEPS)-1:0] step;
            reg [63:0] acc, shifted_a, shifted_b;
            wire active = x_valid && x_func == `ALU_MULQ;
            wire [63:0] operand = x_ir[12] ? {56'd0,x_ir[20:13]} : x_b;
            wire [63:0] a = step == 0 ? x_a : shifted_a;
            wire [63:0] b = step == 0 ? operand : shifted_b;
            wire [63:0] sum = (step == 0 ? 64'd0 : acc) + a * b[MUL_BITS-1:0];
            assign ex_value = active ? sum : alu_value;
            assign mul_wait = active && step != STEPS-1;
            always @(posedge clock) begin
                if (reset || !active || stopped || data_fault)
                    step <= 0;
                else if (!d_wait) begin
                    step <= step + 1'b1;
                    shifted_a <= a << MUL_BITS;
                    shifted_b <= b >> MUL_BITS;
                    acc <= sum;
                end
            end
        end else begin : parallel_product
            assign ex_value = alu_value;
            assign mul_wait = 1'b0;
        end
    endgenerate

    mem_stage memory_access (
        .clock(clock), .reset(reset), .ex_mem_rega(m_store),
        .ex_mem_alu_result(m_value),
        .ex_mem_rd_mem(m_valid && m_read && !stopped),
        .ex_mem_wr_mem(m_valid && m_write && !stopped),
        .Dmem2proc_data(mem2proc_data), .Dmem2proc_tag(mem2proc_tag),
        .Dmem2proc_response(data_owner ? mem2proc_response : 4'd0),
        .mem_result_out(mem_result), .mem_stall_out(d_wait),
        .address_fault(data_fault), .proc2Dmem_command(data_cmd),
        .proc2Dmem_addr(data_addr), .proc2Dmem_data(proc2mem_data)
    );

    wire committing = w_valid && (w_status == `NO_ERROR || w_status == `HALTED_ON_HALT);
    assign pipeline_completed_insts = {3'b000, committing};
    assign pipeline_error_status = w_status;
    assign pipeline_commit_NPC = w_npc;
    wb_stage writeback (
        .clock(clock), .reset(reset), .mem_wb_NPC(w_npc),
        .mem_wb_result(w_value), .mem_wb_take_branch(w_jump),
        .mem_wb_dest_reg_idx(w_dest), .mem_wb_valid_inst(committing),
        .reg_wr_data_out(pipeline_commit_wr_data), .reg_wr_idx_out(pipeline_commit_wr_idx),
        .reg_wr_en_out(pipeline_commit_wr_en)
    );

    // Select the youngest ready producer. The provided register file handles WB.
    wire x_produces = x_valid && x_dest != `ZERO_REG;
    wire m_produces = m_valid && m_dest != `ZERO_REG;
    wire xa = uses_a && x_produces && d_ir[25:21] == x_dest;
    wire xb = uses_b && x_produces && d_ir[20:16] == x_dest;
    wire ma = uses_a && m_produces && d_ir[25:21] == m_dest;
    wire mb = uses_b && m_produces && d_ir[20:16] == m_dest;
    wire [63:0] x_bypass = x_jump ? x_npc : ex_value;
    wire [63:0] m_bypass = m_jump ? m_npc : mem_result;
    wire hazard = ((xa || xb) && (!FORWARD || x_read)) ||
                  ((ma || mb) && !FORWARD);
    wire [63:0] next_a = FORWARD && xa ? x_bypass : FORWARD && ma ? m_bypass : reg_a;
    wire [63:0] next_b = FORWARD && xb ? x_bypass : FORWARD && mb ? m_bypass : reg_b;
    assign redirect = x_valid && (taken != x_prediction) && !d_wait &&
                      !data_fault && !halt_fetch;
    assign corrected_pc = taken ? ex_value : x_npc;
    assign advance = !d_wait && !mul_wait && !hazard && !halt_fetch && !data_fault;

    always @(posedge clock) begin
        if (reset) begin
            d_valid <= 0;
            x_valid <= 0;
            m_valid <= 0;
            w_valid <= 0;
            w_status <= `NO_ERROR;
        end else if (stopped) begin
            // Keep the terminal code visible, without committing HALT twice.
            w_valid <= 0;
            m_valid <= 0;
            x_valid <= 0;
            d_valid <= 0;
        end else begin
            w_valid <= m_valid && !d_wait;
            if (m_valid && !d_wait) begin
                w_status <= data_fault ? `HALTED_ON_MEMORY_ERROR : m_status;
                w_npc <= m_npc;
                w_ir <= m_ir;
                w_jump <= m_jump;
                w_dest <= m_dest;
                w_value <= mem_result;
            end
            if (!d_wait) begin
                m_valid <= x_valid && !mul_wait && !data_fault;
                m_value <= ex_value;
                m_npc <= x_npc;
                m_ir <= x_ir;
                m_status <= x_status;
                m_store <= x_a;
                m_read <= x_read;
                m_write <= x_write;
                m_jump <= x_jump;
                m_dest <= x_dest;
                if (redirect || halt_fetch || data_fault) begin
                    d_valid <= 0;
                    x_valid <= 0;
                end else if (!mul_wait) begin
                    x_valid <= d_valid && !hazard;
                    if (!hazard) begin
                        x_npc <= d_npc;
                        x_ir <= d_ir;
                        x_prediction <= d_prediction;
                        x_a <= next_a;
                        x_b <= next_b;
                        x_sel_a <= sel_a;
                        x_sel_b <= sel_b;
                        x_dest <= dest;
                        x_func <= func;
                        x_cond <= cond;
                        x_jump <= jump;
                        x_read <= rd;
                        x_write <= wr;
                        x_status <= d_fault ? `HALTED_ON_MEMORY_ERROR :
                                    illegal ? `HALTED_ON_ILLEGAL :
                                    halt ? `HALTED_ON_HALT : `NO_ERROR;
                        d_valid <= if_valid_inst_out;
                        d_npc <= if_NPC_out;
                        d_ir <= if_IR_out;
                        d_prediction <= predict_taken;
                        d_fault <= fetch_fault;
                    end
                end
            end
        end
    end

endmodule

`default_nettype wire
