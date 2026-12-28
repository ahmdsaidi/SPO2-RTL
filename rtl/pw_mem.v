`timescale 1ns / 1ps

module pw_mem #(
    parameter integer X_DEPTH     = 10240,
    parameter integer X_ADDR_W    = 14,
    parameter integer W_DEPTH     = 8192,
    parameter integer W_ADDR_W    = 13,
    parameter integer P_DEPTH     = 128,
    parameter integer P_ADDR_W    = 7,
    parameter integer Y_DEPTH     = 20480,
    parameter integer Y_ADDR_W    = 15,
    parameter integer DATA_W      = 8,
    parameter integer ACC_W       = 32,
    parameter         INIT_X      = "",
    parameter         INIT_W      = "",
    parameter         INIT_BIAS   = "",
    parameter         INIT_MULT   = "",
    parameter         INIT_RSHIFT = ""
) (
    input  wire                       clk,

    input  wire [X_ADDR_W-1:0]        x_addr,
    output reg  signed [DATA_W-1:0]   x_rdata,

    input  wire [W_ADDR_W-1:0]        w_addr,
    output reg  signed [DATA_W-1:0]   w_rdata,

    input  wire [P_ADDR_W-1:0]        p_addr,
    output reg  signed [ACC_W-1:0]    bias_rdata,
    output reg  signed [31:0]         mult_rdata,
    output reg  [7:0]                 rshift_rdata,

    input  wire                       y_we,
    input  wire [Y_ADDR_W-1:0]        y_addr,
    input  wire signed [DATA_W-1:0]   y_wdata,

    input  wire [Y_ADDR_W-1:0]        y_raddr,
    output reg  signed [DATA_W-1:0]   y_rdata
);

    // Tanpa reset agar Vivado meng-infer Block RAM (bukan Flip-Flop)
    (* ram_style = "block" *) reg signed [DATA_W-1:0] x_mem      [0:X_DEPTH-1];
    (* ram_style = "block" *) reg signed [DATA_W-1:0] w_mem      [0:W_DEPTH-1];
    (* ram_style = "block" *) reg signed [DATA_W-1:0] y_mem      [0:Y_DEPTH-1];

    reg signed [ACC_W-1:0]  bias_mem   [0:P_DEPTH-1];
    reg signed [31:0]       mult_mem   [0:P_DEPTH-1];
    reg [7:0]               rshift_mem [0:P_DEPTH-1];

    initial begin
        if (INIT_X      != "") $readmemh(INIT_X,      x_mem);
        if (INIT_W      != "") $readmemh(INIT_W,      w_mem);
        if (INIT_BIAS   != "") $readmemh(INIT_BIAS,   bias_mem);
        if (INIT_MULT   != "") $readmemh(INIT_MULT,   mult_mem);
        if (INIT_RSHIFT != "") $readmemh(INIT_RSHIFT, rshift_mem);
    end

    // Latensi baca sinkron: 1 clock cycle
    always @(posedge clk) begin
        x_rdata      <= x_mem[x_addr];
        w_rdata      <= w_mem[w_addr];
        bias_rdata   <= bias_mem[p_addr];
        mult_rdata   <= mult_mem[p_addr];
        rshift_rdata <= rshift_mem[p_addr];

        if (y_we) begin
            y_mem[y_addr] <= y_wdata;
        end
        y_rdata <= y_mem[y_raddr];
    end

endmodule
