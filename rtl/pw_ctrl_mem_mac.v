`timescale 1ns / 1ps

// Wrapper integrasi Sisi 2: pw_ctrl + pw_mem <-> pw_mac_array (tanpa pw_requant)
module pw_ctrl_mem_mac #(
    parameter integer P        = 1,
    parameter integer MEM_LAT  = 1,
    parameter integer MAC_LAT  = 1,
    parameter integer REQ_LAT  = 8,
    parameter integer X_ADDR_W = 14,
    parameter integer W_ADDR_W = 13,
    parameter integer P_ADDR_W = 7,
    parameter integer Y_ADDR_W = 15,
    parameter integer DATA_W   = 8,
    parameter integer ACC_W    = 32
) (
    input  wire                       clk,
    input  wire                       rst_n,

    input  wire                       start,
    output wire                       busy,
    output wire                       done,

    input  wire [6:0]                 cfg_cin,
    input  wire [7:0]                 cfg_cout,
    input  wire [9:0]                 cfg_len,
    input  wire signed [DATA_W-1:0]   cfg_zp_out,
    input  wire signed [DATA_W-1:0]   cfg_qmin,
    input  wire signed [DATA_W-1:0]   cfg_qmax,

    output wire                       acc_valid,
    output wire signed [ACC_W-1:0]    acc_out,
    output wire                       acc_busy,

    output wire signed [31:0]         mult_in,
    output wire [4:0]                 rshift_in,
    output wire signed [DATA_W-1:0]   zp_out,
    output wire signed [DATA_W-1:0]   qmin,
    output wire signed [DATA_W-1:0]   qmax,
    output wire                       y_we,
    output wire [Y_ADDR_W-1:0]        y_addr
);

    wire [X_ADDR_W-1:0]      x_addr;
    wire [W_ADDR_W-1:0]      w_addr;
    wire [P_ADDR_W-1:0]      p_addr;

    wire signed [DATA_W-1:0] x_rdata;
    wire signed [DATA_W-1:0] w_rdata;
    wire signed [ACC_W-1:0]  bias_rdata;
    wire signed [31:0]       mult_rdata;
    wire [7:0]               rshift_rdata;

    wire                     valid_in;
    wire                     first_ci;
    wire                     last_ci;

    pw_ctrl #(
        .MEM_LAT  (MEM_LAT),
        .MAC_LAT  (MAC_LAT),
        .REQ_LAT  (REQ_LAT),
        .X_ADDR_W (X_ADDR_W),
        .W_ADDR_W (W_ADDR_W),
        .P_ADDR_W (P_ADDR_W),
        .Y_ADDR_W (Y_ADDR_W),
        .DATA_W   (DATA_W)
    ) u_ctrl (
        .clk          (clk),
        .rst_n        (rst_n),
        .start        (start),
        .busy         (busy),
        .done         (done),
        .cfg_cin      (cfg_cin),
        .cfg_cout     (cfg_cout),
        .cfg_len      (cfg_len),
        .cfg_zp_out   (cfg_zp_out),
        .cfg_qmin     (cfg_qmin),
        .cfg_qmax     (cfg_qmax),
        .x_addr       (x_addr),
        .w_addr       (w_addr),
        .p_addr       (p_addr),
        .mult_rdata   (mult_rdata),
        .rshift_rdata (rshift_rdata),
        .mult_in      (mult_in),
        .rshift_in    (rshift_in),
        .valid_in     (valid_in),
        .first_ci     (first_ci),
        .last_ci      (last_ci),
        .zp_out       (zp_out),
        .qmin         (qmin),
        .qmax         (qmax),
        .y_we         (y_we),
        .y_addr       (y_addr)
    );

    pw_mem #(
        .X_ADDR_W (X_ADDR_W),
        .W_ADDR_W (W_ADDR_W),
        .P_ADDR_W (P_ADDR_W),
        .Y_ADDR_W (Y_ADDR_W),
        .DATA_W   (DATA_W),
        .ACC_W    (ACC_W)
    ) u_mem (
        .clk          (clk),
        .x_addr       (x_addr),
        .x_rdata      (x_rdata),
        .w_addr       (w_addr),
        .w_rdata      (w_rdata),
        .p_addr       (p_addr),
        .bias_rdata   (bias_rdata),
        .mult_rdata   (mult_rdata),
        .rshift_rdata (rshift_rdata),
        .y_we         (1'b0),
        .y_addr       ({Y_ADDR_W{1'b0}}),
        .y_wdata      ({DATA_W{1'b0}}),
        .y_raddr      ({Y_ADDR_W{1'b0}}),
        .y_rdata      ()
    );

    pw_mac_array #(
        .P     (P),
        .ACC_W (ACC_W)
    ) u_mac (
        .clk       (clk),
        .rst_n     (rst_n),
        .in_valid  (valid_in),
        .first_ci  (first_ci),
        .last_ci   (last_ci),
        .x_in      (x_rdata),
        .w_in      (w_rdata),
        .bias_in   (bias_rdata),
        .acc_valid (acc_valid),
        .acc_out   (acc_out),
        .acc_busy  (acc_busy)
    );

endmodule
