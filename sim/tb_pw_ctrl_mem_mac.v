`timescale 1ns / 1ps

module tb_pw_ctrl_mem_mac;

    localparam integer P        = 1;
    localparam integer MEM_LAT  = 1;
    localparam integer MAC_LAT  = 1;
    localparam integer REQ_LAT  = 8;
    localparam integer X_ADDR_W = 14;
    localparam integer W_ADDR_W = 13;
    localparam integer P_ADDR_W = 7;
    localparam integer Y_ADDR_W = 15;
    localparam integer DATA_W   = 8;
    localparam integer ACC_W    = 32;

    // Ubah HEX_BASE ke path absolut jika menjalankan di subfolder simulasi Vivado
    localparam HEX_BASE = "reports/hex";

    reg                       clk;
    reg                       rst_n;
    reg                       start;
    wire                      busy;
    wire                      done;

    reg  [6:0]                cfg_cin;
    reg  [7:0]                cfg_cout;
    reg  [9:0]                cfg_len;
    reg  signed [DATA_W-1:0]  cfg_zp_out;
    reg  signed [DATA_W-1:0]  cfg_qmin;
    reg  signed [DATA_W-1:0]  cfg_qmax;

    wire                      acc_valid;
    wire signed [ACC_W-1:0]   acc_out;
    wire                      acc_busy;

    wire signed [31:0]        mult_in;
    wire [4:0]                rshift_in;
    wire signed [DATA_W-1:0]  zp_out;
    wire signed [DATA_W-1:0]  qmin;
    wire signed [DATA_W-1:0]  qmax;
    wire                      y_we;
    wire [Y_ADDR_W-1:0]       y_addr;

    integer total_errors;
    integer cycle_cnt;

    pw_ctrl_mem_mac #(
        .P        (P),
        .MEM_LAT  (MEM_LAT),
        .MAC_LAT  (MAC_LAT),
        .REQ_LAT  (REQ_LAT),
        .X_ADDR_W (X_ADDR_W),
        .W_ADDR_W (W_ADDR_W),
        .P_ADDR_W (P_ADDR_W),
        .Y_ADDR_W (Y_ADDR_W),
        .DATA_W   (DATA_W),
        .ACC_W    (ACC_W)
    ) dut (
        .clk        (clk),
        .rst_n      (rst_n),
        .start      (start),
        .busy       (busy),
        .done       (done),
        .cfg_cin    (cfg_cin),
        .cfg_cout   (cfg_cout),
        .cfg_len    (cfg_len),
        .cfg_zp_out (cfg_zp_out),
        .cfg_qmin   (cfg_qmin),
        .cfg_qmax   (cfg_qmax),
        .acc_valid  (acc_valid),
        .acc_out    (acc_out),
        .acc_busy   (acc_busy),
        .mult_in    (mult_in),
        .rshift_in  (rshift_in),
        .zp_out     (zp_out),
        .qmin       (qmin),
        .qmax       (qmax),
        .y_we       (y_we),
        .y_addr     (y_addr)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    always @(posedge clk) begin
        if (rst_n) cycle_cnt = cycle_cnt + 1;
    end

    task do_reset;
        begin
            rst_n      = 1'b0;
            start      = 1'b0;
            cfg_cin    = 7'd0;
            cfg_cout   = 8'd0;
            cfg_len    = 10'd0;
            cfg_zp_out = -8'sd128;
            cfg_qmin   = -8'sd128;
            cfg_qmax   = 8'sd127;
            cycle_cnt  = 0;
            repeat (4) @(posedge clk);
            rst_n = 1'b1;
            repeat (2) @(posedge clk);
        end
    endtask

    function signed [ACC_W-1:0] ref_acc;
        input integer f_t;
        input integer f_co;
        input integer f_cin;
        integer ci;
        reg signed [ACC_W-1:0] sum;
        begin
            sum = dut.u_mem.bias_mem[f_co];
            for (ci = 0; ci < f_cin; ci = ci + 1) begin
                sum = sum + (dut.u_mem.x_mem[f_t * f_cin + ci] *
                             dut.u_mem.w_mem[f_co * f_cin + ci]);
            end
            ref_acc = sum;
        end
    endfunction

    task run_layer_mac_check;
        input [255:0] label;
        input integer t_len;
        input integer t_cin;
        input integer t_cout;
        input [1023:0] f_x;
        input [1023:0] f_w;
        input [1023:0] f_bias;
        input [1023:0] f_mult;
        input [1023:0] f_rshift;
        input integer show_first_samples;

        integer n_out;
        integer out_cnt;
        integer err_cnt;
        integer start_cyc;
        integer run_cyc;
        integer cur_t, cur_co;
        reg signed [ACC_W-1:0] exp_acc;
        begin
            $display("------------------------------------------------------------");
            $display("[TEST] SISI2 %0s (L=%0d, Cin=%0d, Cout=%0d)",
                     label, t_len, t_cin, t_cout);

            do_reset();

            $readmemh(f_x,      dut.u_mem.x_mem);
            $readmemh(f_w,      dut.u_mem.w_mem);
            $readmemh(f_bias,   dut.u_mem.bias_mem);
            $readmemh(f_mult,   dut.u_mem.mult_mem);
            $readmemh(f_rshift, dut.u_mem.rshift_mem);

            cfg_len    = t_len[9:0];
            cfg_cin    = t_cin[6:0];
            cfg_cout   = t_cout[7:0];
            cfg_zp_out = -8'sd128;
            cfg_qmin   = -8'sd128;
            cfg_qmax   = 8'sd127;

            n_out   = t_len * t_cout;
            out_cnt = 0;
            err_cnt = 0;

            start_cyc = cycle_cnt;
            @(negedge clk); start = 1'b1;
            @(posedge clk);
            @(negedge clk); start = 1'b0;

            while (!done) begin
                @(posedge clk);
                #1;
                if (acc_busy !== 1'b0) begin
                    $display("[FAIL] %0s: acc_busy harus 0 saat P=1!", label);
                    err_cnt = err_cnt + 1;
                end
                if (acc_valid) begin
                    cur_t   = out_cnt / t_cout;
                    cur_co  = out_cnt % t_cout;
                    exp_acc = ref_acc(cur_t, cur_co, t_cin);

                    if (show_first_samples && (out_cnt < 2)) begin
                        $display("  sample (t=%0d,co=%0d): acc_out=%0d (exp=%0d) mult_in=%0d rshift_in=%0d",
                                 cur_t, cur_co, acc_out, exp_acc, mult_in, rshift_in);
                    end

                    if (acc_out !== exp_acc) begin
                        if (err_cnt < 10) begin
                            $display("[FAIL] %0s (t=%0d,co=%0d): acc_out=%0d != exp=%0d",
                                     label, cur_t, cur_co, acc_out, exp_acc);
                        end
                        err_cnt = err_cnt + 1;
                    end
                    if (mult_in !== dut.u_mem.mult_mem[cur_co]) begin
                        if (err_cnt < 10) begin
                            $display("[FAIL] %0s (t=%0d,co=%0d): mult_in=%0d != exp=%0d",
                                     label, cur_t, cur_co, mult_in, dut.u_mem.mult_mem[cur_co]);
                        end
                        err_cnt = err_cnt + 1;
                    end
                    if (rshift_in !== dut.u_mem.rshift_mem[cur_co][4:0]) begin
                        if (err_cnt < 10) begin
                            $display("[FAIL] %0s (t=%0d,co=%0d): rshift_in=%0d != exp=%0d",
                                     label, cur_t, cur_co, rshift_in, dut.u_mem.rshift_mem[cur_co][4:0]);
                        end
                        err_cnt = err_cnt + 1;
                    end
                    out_cnt = out_cnt + 1;
                end
            end

            run_cyc = cycle_cnt - start_cyc;
            if (out_cnt !== n_out) begin
                $display("[FAIL] %0s: jumlah acc_valid=%0d != expected=%0d",
                         label, out_cnt, n_out);
                err_cnt = err_cnt + 1;
            end

            if (err_cnt == 0) begin
                $display("[PASS] SISI2 %0s | %0d/%0d acc_out + mult/rshift COCOK (0 selisih) | cycles=%0d",
                         label, out_cnt, n_out, run_cyc);
            end else begin
                $display("[FAIL] SISI2 %0s | %0d error dari %0d output",
                         label, err_cnt, n_out);
                total_errors = total_errors + err_cnt;
            end
        end
    endtask

    initial begin
        total_errors = 0;

        run_layer_mac_check(
            "PW1_op7", 625, 16, 32,
            {HEX_BASE, "/pw_op7/x.hex"},
            {HEX_BASE, "/pw_op7/w.hex"},
            {HEX_BASE, "/pw_op7/bias.hex"},
            {HEX_BASE, "/pw_op7/mult.hex"},
            {HEX_BASE, "/pw_op7/rshift.hex"},
            1
        );

        run_layer_mac_check(
            "PW2_op16", 312, 32, 64,
            {HEX_BASE, "/pw_op16/x.hex"},
            {HEX_BASE, "/pw_op16/w.hex"},
            {HEX_BASE, "/pw_op16/bias.hex"},
            {HEX_BASE, "/pw_op16/mult.hex"},
            {HEX_BASE, "/pw_op16/rshift.hex"},
            0
        );

        run_layer_mac_check(
            "PW3_op25", 156, 64, 128,
            {HEX_BASE, "/pw_op25/x.hex"},
            {HEX_BASE, "/pw_op25/w.hex"},
            {HEX_BASE, "/pw_op25/bias.hex"},
            {HEX_BASE, "/pw_op25/mult.hex"},
            {HEX_BASE, "/pw_op25/rshift.hex"},
            0
        );

        $display("============================================================");
        if (total_errors == 0) begin
            $display("INTEGRASI SISI 2 LULUS! Total error = 0 (BIT-EXACT 100%%)");
        end else begin
            $display("INTEGRASI SISI 2 GAGAL! Total error = %0d", total_errors);
        end
        $display("============================================================");
        $finish;
    end

endmodule
