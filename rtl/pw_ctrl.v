`timescale 1ns / 1ps

module pw_ctrl #(
    parameter integer MEM_LAT  = 1, // latensi baca sinkron pw_mem (wajib >= 1)
    parameter integer MAC_LAT  = 1, // latensi pw_mac_array (valid_in -> acc_valid)
    parameter integer REQ_LAT  = 2, // latensi pw_requant (in_valid -> out_valid)
    parameter integer X_ADDR_W = 14,
    parameter integer W_ADDR_W = 13,
    parameter integer P_ADDR_W = 7,
    parameter integer Y_ADDR_W = 15,
    parameter integer DATA_W   = 8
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

    output wire [X_ADDR_W-1:0]        x_addr,
    output wire [W_ADDR_W-1:0]        w_addr,
    output wire [P_ADDR_W-1:0]        p_addr,

    input  wire signed [31:0]         mult_rdata,
    input  wire [7:0]                 rshift_rdata,
    output wire signed [31:0]         mult_in,
    output wire [4:0]                 rshift_in,

    output wire                       valid_in,
    output wire                       first_ci,
    output wire                       last_ci,

    output reg  signed [DATA_W-1:0]   zp_out,
    output reg  signed [DATA_W-1:0]   qmin,
    output reg  signed [DATA_W-1:0]   qmax,

    output wire                       y_we,
    output wire [Y_ADDR_W-1:0]        y_addr
);

    localparam integer TOTAL_LAT = MEM_LAT + MAC_LAT + REQ_LAT;

    localparam [1:0] S_IDLE  = 2'd0;
    localparam [1:0] S_RUN   = 2'd1;
    localparam [1:0] S_DRAIN = 2'd2;
    localparam [1:0] S_DONE  = 2'd3;

    reg [1:0]          state;
    reg                start_q;
    wire               start_pulse;

    reg [6:0]          cin_r;
    reg [7:0]          cout_r;
    reg [9:0]          len_r;

    reg [9:0]          t_cnt;
    reg [7:0]          co_cnt;
    reg [6:0]          ci_cnt;

    reg [X_ADDR_W-1:0] x_base;
    reg [X_ADDR_W-1:0] x_addr_r;
    reg [W_ADDR_W-1:0] w_addr_r;
    reg [Y_ADDR_W-1:0] y_addr_cnt;
    reg [7:0]          drain_cnt;

    wire               run_active;
    wire               ci_last_w;
    wire               co_last_w;
    wire               t_last_w;
    wire               cfg_zero_w;

    wire               raw_valid;
    wire               raw_first_ci;
    wire               raw_last_ci;
    wire               raw_y_we;
    wire [Y_ADDR_W-1:0] raw_y_addr;

    // Deteksi tepi naik agar aman jika start ditahan lebih dari 1 cycle
    assign start_pulse = start & ~start_q;
    assign cfg_zero_w  = (cfg_cin == 7'd0) || (cfg_cout == 8'd0) || (cfg_len == 10'd0);

    assign run_active  = (state == S_RUN);
    assign busy        = (state == S_RUN) || (state == S_DRAIN);
    assign done        = (state == S_DONE);

    assign ci_last_w   = (ci_cnt == (cin_r  - 7'd1));
    assign co_last_w   = (co_cnt == (cout_r - 8'd1));
    assign t_last_w    = (t_cnt  == (len_r  - 10'd1));

    assign x_addr      = run_active ? x_addr_r : {X_ADDR_W{1'b0}};
    assign w_addr      = run_active ? w_addr_r : {W_ADDR_W{1'b0}};
    assign p_addr      = run_active ? co_cnt[P_ADDR_W-1:0] : {P_ADDR_W{1'b0}};

    assign raw_valid    = run_active;
    assign raw_first_ci = run_active && (ci_cnt == 7'd0);
    assign raw_last_ci  = run_active && ci_last_w;
    assign raw_y_we     = raw_last_ci;
    assign raw_y_addr   = y_addr_cnt;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state      <= S_IDLE;
            start_q    <= 1'b0;
            cin_r      <= 7'd0;
            cout_r     <= 8'd0;
            len_r      <= 10'd0;
            zp_out     <= {DATA_W{1'b0}};
            qmin       <= {DATA_W{1'b0}};
            qmax       <= {DATA_W{1'b0}};
            t_cnt      <= 10'd0;
            co_cnt     <= 8'd0;
            ci_cnt     <= 7'd0;
            x_base     <= {X_ADDR_W{1'b0}};
            x_addr_r   <= {X_ADDR_W{1'b0}};
            w_addr_r   <= {W_ADDR_W{1'b0}};
            y_addr_cnt <= {Y_ADDR_W{1'b0}};
            drain_cnt  <= 8'd0;
        end else begin
            start_q <= start;

            case (state)
                S_IDLE, S_DONE: begin
                    if (start_pulse) begin
                        cin_r      <= cfg_cin;
                        cout_r     <= cfg_cout;
                        len_r      <= cfg_len;
                        zp_out     <= cfg_zp_out;
                        qmin       <= cfg_qmin;
                        qmax       <= cfg_qmax;
                        t_cnt      <= 10'd0;
                        co_cnt     <= 8'd0;
                        ci_cnt     <= 7'd0;
                        x_base     <= {X_ADDR_W{1'b0}};
                        x_addr_r   <= {X_ADDR_W{1'b0}};
                        w_addr_r   <= {W_ADDR_W{1'b0}};
                        y_addr_cnt <= {Y_ADDR_W{1'b0}};
                        drain_cnt  <= 8'd0;

                        if (cfg_zero_w) begin
                            state <= S_DONE;
                        end else begin
                            state <= S_RUN;
                        end
                    end
                end

                S_RUN: begin
                    if (ci_last_w) begin
                        ci_cnt     <= 7'd0;
                        y_addr_cnt <= y_addr_cnt + {{(Y_ADDR_W-1){1'b0}}, 1'b1};

                        if (co_last_w) begin
                            co_cnt   <= 8'd0;
                            w_addr_r <= {W_ADDR_W{1'b0}};

                            if (t_last_w) begin
                                drain_cnt <= 8'd0;
                                if (TOTAL_LAT == 0) begin
                                    state <= S_DONE;
                                end else begin
                                    state <= S_DRAIN;
                                end
                            end else begin
                                t_cnt    <= t_cnt + 10'd1;
                                x_base   <= x_base + {{(X_ADDR_W-7){1'b0}}, cin_r};
                                x_addr_r <= x_base + {{(X_ADDR_W-7){1'b0}}, cin_r};
                            end
                        end else begin
                            co_cnt   <= co_cnt + 8'd1;
                            w_addr_r <= w_addr_r + {{(W_ADDR_W-1){1'b0}}, 1'b1};
                            x_addr_r <= x_base;
                        end
                    end else begin
                        ci_cnt   <= ci_cnt + 7'd1;
                        x_addr_r <= x_addr_r + {{(X_ADDR_W-1){1'b0}}, 1'b1};
                        w_addr_r <= w_addr_r + {{(W_ADDR_W-1){1'b0}}, 1'b1};
                    end
                end

                S_DRAIN: begin
                    if (drain_cnt == (TOTAL_LAT - 1)) begin
                        drain_cnt <= 8'd0;
                        state     <= S_DONE;
                    end else begin
                        drain_cnt <= drain_cnt + 8'd1;
                    end
                end

                default: begin
                    state <= S_IDLE;
                end
            endcase
        end
    end

    // Tunda MEM_LAT cycle agar kontrol sejajar dengan keluaran BRAM
    generate
        if (MEM_LAT == 0) begin : gen_ctrl_align_0
            assign valid_in = raw_valid;
            assign first_ci = raw_first_ci;
            assign last_ci  = raw_last_ci;
        end else begin : gen_ctrl_align_n
            reg [MEM_LAT-1:0] valid_pipe;
            reg [MEM_LAT-1:0] first_pipe;
            reg [MEM_LAT-1:0] last_pipe;
            integer i;

            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    valid_pipe <= {MEM_LAT{1'b0}};
                    first_pipe <= {MEM_LAT{1'b0}};
                    last_pipe  <= {MEM_LAT{1'b0}};
                end else begin
                    valid_pipe[0] <= raw_valid;
                    first_pipe[0] <= raw_first_ci;
                    last_pipe[0]  <= raw_last_ci;
                    for (i = 1; i < MEM_LAT; i = i + 1) begin
                        valid_pipe[i] <= valid_pipe[i-1];
                        first_pipe[i] <= first_pipe[i-1];
                        last_pipe[i]  <= last_pipe[i-1];
                    end
                end
            end

            assign valid_in = valid_pipe[MEM_LAT-1];
            assign first_ci = first_pipe[MEM_LAT-1];
            assign last_ci  = last_pipe[MEM_LAT-1];
        end
    endgenerate

    // Tunda MAC_LAT cycle agar mult/rshift sejajar dengan acc_out
    generate
        if (MAC_LAT == 0) begin : gen_param_align_0
            assign mult_in   = mult_rdata;
            assign rshift_in = rshift_rdata[4:0];
        end else begin : gen_param_align_n
            reg signed [31:0] mult_pipe   [0:MAC_LAT-1];
            reg [4:0]         rshift_pipe [0:MAC_LAT-1];
            integer j;

            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    for (j = 0; j < MAC_LAT; j = j + 1) begin
                        mult_pipe[j]   <= 32'sd0;
                        rshift_pipe[j] <= 5'd0;
                    end
                end else begin
                    mult_pipe[0]   <= mult_rdata;
                    rshift_pipe[0] <= rshift_rdata[4:0];
                    for (j = 1; j < MAC_LAT; j = j + 1) begin
                        mult_pipe[j]   <= mult_pipe[j-1];
                        rshift_pipe[j] <= rshift_pipe[j-1];
                    end
                end
            end

            assign mult_in   = mult_pipe[MAC_LAT-1];
            assign rshift_in = rshift_pipe[MAC_LAT-1];
        end
    endgenerate

    // Tunda TOTAL_LAT cycle agar y_we/y_addr sejajar dengan out_valid/y_out
    generate
        if (TOTAL_LAT == 0) begin : gen_y_align_0
            assign y_we   = raw_y_we;
            assign y_addr = raw_y_addr;
        end else begin : gen_y_align_n
            reg [TOTAL_LAT-1:0] y_we_pipe;
            reg [Y_ADDR_W-1:0]  y_addr_pipe [0:TOTAL_LAT-1];
            integer k;

            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    y_we_pipe <= {TOTAL_LAT{1'b0}};
                    for (k = 0; k < TOTAL_LAT; k = k + 1) begin
                        y_addr_pipe[k] <= {Y_ADDR_W{1'b0}};
                    end
                end else begin
                    y_we_pipe[0]   <= raw_y_we;
                    y_addr_pipe[0] <= raw_y_addr;
                    for (k = 1; k < TOTAL_LAT; k = k + 1) begin
                        y_we_pipe[k]   <= y_we_pipe[k-1];
                        y_addr_pipe[k] <= y_addr_pipe[k-1];
                    end
                end
            end

            assign y_we   = y_we_pipe[TOTAL_LAT-1];
            assign y_addr = y_addr_pipe[TOTAL_LAT-1];
        end
    endgenerate

endmodule
