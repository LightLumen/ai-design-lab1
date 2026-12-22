`timescale 1ns/100ps
`default_nettype none
`include "sys_defs.vh"

// The data port may have one outstanding read. A store retires on grant.
module mem_stage (
    input wire clock, reset,
    input wire [63:0] ex_mem_rega, ex_mem_alu_result,
    input wire ex_mem_rd_mem, ex_mem_wr_mem,
    input wire [63:0] Dmem2proc_data,
    input wire [3:0] Dmem2proc_tag, Dmem2proc_response,
    output wire [63:0] mem_result_out,
    output wire mem_stall_out, address_fault,
    output wire [1:0] proc2Dmem_command,
    output wire [63:0] proc2Dmem_addr, proc2Dmem_data
);
    reg [3:0] pending;
    wire returned = pending != 0 && Dmem2proc_tag == pending;
    assign address_fault = (ex_mem_rd_mem || ex_mem_wr_mem) &&
                           ex_mem_alu_result >= `MEM_SIZE_IN_BYTES;
    wire issue = !reset && !address_fault && pending == 0;
    assign proc2Dmem_command = !issue ? `BUS_NONE :
                               ex_mem_rd_mem ? `BUS_LOAD :
                               ex_mem_wr_mem ? `BUS_STORE : `BUS_NONE;
    assign proc2Dmem_addr = {ex_mem_alu_result[63:3], 3'b0};
    assign proc2Dmem_data = ex_mem_rega;
    assign mem_stall_out = !address_fault &&
        ((ex_mem_rd_mem && !returned) || (ex_mem_wr_mem && Dmem2proc_response == 0));
    assign mem_result_out = ex_mem_rd_mem ? Dmem2proc_data : ex_mem_alu_result;

    always @(posedge clock) begin
        if (reset || returned)
            pending <= 0;
        else if (proc2Dmem_command == `BUS_LOAD)
            pending <= Dmem2proc_response;
    end
endmodule
`default_nettype wire
