`timescale 1ns/100ps
`default_nettype none
`include "sys_defs.vh"

module if_stage #(parameter PREDICT = 0) (
    input wire clock, reset, advance,
    input wire ex_mem_take_branch,
    input wire [63:0] ex_mem_target_pc, Imem2proc_data,
    input wire Imem_valid,
    output wire [63:0] if_NPC_out,
    output wire [31:0] if_IR_out,
    output wire [63:0] proc2Imem_addr,
    output wire if_valid_inst_out, predicted_taken, fetch_fault
);
    reg [63:0] pc;
    assign proc2Imem_addr = pc;
    assign if_NPC_out = pc + 64'd4;
    assign fetch_fault = pc >= `MEM_SIZE_IN_BYTES;
    assign if_valid_inst_out = !reset && (Imem_valid || fetch_fault);
    assign if_IR_out = Imem_valid && !fetch_fault ?
                       (pc[2] ? Imem2proc_data[63:32] : Imem2proc_data[31:0]) :
                       `NOOP_INST;

    // Static prediction never needs a target table. Indirect jumps wait for EX.
    wire [5:0] op = if_IR_out[31:26];
    assign predicted_taken = PREDICT && (op == `BR_INST || op == `BSR_INST ||
                              (op[5:3] == 3'b111 && if_IR_out[20]));
    wire [63:0] displacement = {{41{if_IR_out[20]}}, if_IR_out[20:0], 2'b00};
    always @(posedge clock) begin
        if (reset)
            pc <= 0;
        else if (ex_mem_take_branch)
            pc <= ex_mem_target_pc;
        else if (advance && if_valid_inst_out)
            pc <= predicted_taken ? if_NPC_out + displacement : if_NPC_out;
    end
endmodule
`default_nettype wire
