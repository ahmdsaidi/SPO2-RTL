`timescale 1ns/1ps

// One accepted input contributes to P consecutive output channels.
// Lane 0 occupies the least significant slice of w_in and bias_in.
// Sample inputs on a rising clk edge when rst_n && in_valid && !acc_busy.
// first_ci and last_ci refer to that same input (both may be asserted).
module pw_mac_array #(
    parameter integer P = 1,
    parameter integer ACC_W = 32
) (
    input  wire                     clk,
    input  wire                     rst_n,
    input  wire                     in_valid,
    input  wire                     first_ci,
    input  wire                     last_ci,
    input  wire signed [7:0]        x_in,
    input  wire [P*8-1:0]           w_in,
    input  wire [P*ACC_W-1:0]       bias_in,
    output reg                      acc_valid,
    output wire signed [ACC_W-1:0]  acc_out,
    output wire                     acc_busy
);
    wire accept = in_valid && !acc_busy;
    reg signed [ACC_W-1:0] acc_q [0:P-1];

    genvar lane;
    generate
        for (lane = 0; lane < P; lane = lane + 1) begin : mac_lane
            wire signed [7:0] weight = w_in[lane*8 +: 8];
            wire signed [ACC_W-1:0] bias = bias_in[lane*ACC_W +: ACC_W];
            wire signed [15:0] product = x_in * weight;
            wire signed [ACC_W-1:0] base = first_ci ? bias : acc_q[lane];
            // Both operands are signed, so addition sign-extends the product.
            wire signed [ACC_W-1:0] acc_d = base + product;

            always @(posedge clk) begin
                if (!rst_n)
                    acc_q[lane] <= 0;
                else if (accept)
                    acc_q[lane] <= acc_d;
            end
        end

        if (P == 1) begin : single_output
            assign acc_busy = 1'b0;
            assign acc_out = acc_q[0];
            always @(posedge clk) begin
                if (!rst_n)
                    acc_valid <= 1'b0;
                else
                    acc_valid <= in_valid && last_ci;
            end
        end else begin : serial_output
            reg [$clog2(P)-1:0] lane_index;
            // The accumulator bank holds all final sums during serialization.
            // The consumer samples one result per rising edge while acc_valid.
            // The edge consuming the last lane can also accept the next input.
            assign acc_busy = acc_valid && (lane_index != P-1);
            assign acc_out = acc_q[lane_index];

            always @(posedge clk) begin
                if (!rst_n) begin
                    lane_index <= 0;
                    acc_valid <= 1'b0;
                end else if (acc_busy) begin
                    lane_index <= lane_index + 1'b1;
                end else begin
                    lane_index <= 0;
                    acc_valid <= in_valid && last_ci;
                end
            end
        end
    endgenerate
endmodule
