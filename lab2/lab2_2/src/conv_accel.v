`timescale 1ns/1ps
`default_nettype none

// Output-stationary cross-correlation with a configurable dot-product width.
// README.md defines the numerical operation and the interface timing.
module conv_accel #(
    parameter integer IN_H   = 5,
    parameter integer IN_W   = 6,
    parameter integer IN_C   = 2,
    parameter integer OUT_C  = 3,
    parameter integer K_H    = 3,
    parameter integer K_W    = 3,
    parameter integer STRIDE = 1,
    parameter integer PAD    = 1,
    parameter integer LANES  = 18
) (
    input  wire               clk,
    input  wire               rst_n,      // Synchronous, active-low reset

    input  wire               load_we,
    input  wire               load_sel,   // 0: input [y][x][ic]; 1: weight [oc][ky][kx][ic]
    input  wire        [15:0] load_addr,
    input  wire signed  [7:0] load_data,

    input  wire               start,
    output wire               busy,
    output wire               done,       // One-cycle pulse immediately after the final transfer edge

    output wire               out_valid,
    input  wire               out_ready,
    output wire signed [31:0] out_data    // Output order: [oy][ox][oc]
);

    localparam integer OUT_H = (IN_H + 2*PAD - K_H) / STRIDE + 1;
    localparam integer OUT_W = (IN_W + 2*PAD - K_W) / STRIDE + 1;
    localparam integer TAPS = K_H*K_W*IN_C;
    localparam integer WIDTH = LANES < TAPS ? LANES : TAPS;
    localparam integer GROUPS = (TAPS + WIDTH - 1) / WIDTH;
    localparam integer LEAVES = 1 << $clog2(WIDTH);
    localparam integer X_BITS = OUT_W > 1 ? $clog2(OUT_W) : 1;
    localparam integer Y_BITS = OUT_H > 1 ? $clog2(OUT_H) : 1;
    localparam integer C_BITS = OUT_C > 1 ? $clog2(OUT_C) : 1;
    localparam integer G_BITS = GROUPS > 1 ? $clog2(GROUPS) : 1;

    reg signed [7:0] image [0:IN_H*IN_W*IN_C-1];
    reg signed [7:0] weight [0:OUT_C*TAPS-1];
    reg [Y_BITS-1:0] oy;
    reg [X_BITS-1:0] ox;
    reg [C_BITS-1:0] oc;
    reg [G_BITS-1:0] tap_group;
    reg signed [31:0] partial_sum;
    reg running, finished;

    // Contents survive between frames. Only the idle load port can write.
    always @(posedge clk) begin
        if (rst_n && !running && !start && load_we) begin
            if (load_sel)
                weight[load_addr] <= load_data;
            else
                image[load_addr] <= load_data;
        end
    end

    // Each group covers consecutive (ky,kx,ic) taps. All lanes read the
    // same output channel. A ragged last group contributes zeros past TAPS.
    wire signed [31:0] tree [1:2*LEAVES-1];
    genvar lane, node;
    generate
        for (lane=0; lane<LEAVES; lane=lane+1) begin : dot
            if (lane<WIDTH) begin : mac
                wire [31:0] tap = tap_group*WIDTH + lane;
                wire [31:0] ky = tap / (K_W*IN_C);
                wire [31:0] kx = (tap / IN_C) % K_W;
                wire [31:0] ic = tap % IN_C;
                // Unsigned underflow for top/left padding also fails '<'.
                wire [31:0] iy = oy*STRIDE + ky - PAD;
                wire [31:0] ix = ox*STRIDE + kx - PAD;
                wire inside_image = iy < IN_H && ix < IN_W;
                wire [15:0] input_index = (iy*IN_W+ix)*IN_C + ic;
                wire [15:0] weight_index = oc*TAPS + tap;
                wire signed [7:0] pixel = inside_image ? image[input_index] : 8'sd0;
                wire signed [7:0] coeff = tap<TAPS ? weight[weight_index] : 8'sd0;
                wire signed [15:0] product = pixel * coeff;
                assign tree[LEAVES+lane] = {{16{product[15]}}, product};
            end else begin : zero
                assign tree[LEAVES+lane] = 32'sd0;
            end
        end
        for (node=1; node<LEAVES; node=node+1) begin : reduce
            assign tree[node] = tree[2*node] + tree[2*node+1];
        end
    endgenerate

    // The final group bypasses the accumulator register. Backpressure
    // freezes its operands, so no extra output cycle or skid buffer is needed.
    assign busy = running;
    assign done = finished;
    assign out_valid = running && tap_group == GROUPS-1;
    assign out_data = partial_sum + tree[1];

    always @(posedge clk) begin
        if (!rst_n) begin
            running <= 1'b0;
            finished <= 1'b0;
            oy <= 0;
            ox <= 0;
            oc <= 0;
            tap_group <= 0;
            partial_sum <= 0;
        end else begin
            finished <= 1'b0;
            if (!running) begin
                if (start)
                    running <= 1'b1;
            end else if (!out_valid) begin
                partial_sum <= out_data;
                tap_group <= tap_group + 1'b1;
            end else if (out_ready) begin
                partial_sum <= 0;
                tap_group <= 0;
                // Increment the fastest-varying coordinate first. The final
                // handshake wraps all three counters, ready for a new frame.
                if (oc != OUT_C-1) begin
                    oc <= oc + 1'b1;
                end else begin
                    oc <= 0;
                    if (ox != OUT_W-1) begin
                        ox <= ox + 1'b1;
                    end else begin
                        ox <= 0;
                        if (oy != OUT_H-1) begin
                            oy <= oy + 1'b1;
                        end else begin
                            oy <= 0;
                            running <= 1'b0;
                            finished <= 1'b1;
                        end
                    end
                end
            end
        end
    end
endmodule

`default_nettype wire
