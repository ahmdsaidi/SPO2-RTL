`timescale 1ns / 1ps

module tb_pw_top;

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
    localparam integer Y_DEPTH  = 20480;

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

    reg  [Y_ADDR_W-1:0]       y_raddr;
    wire signed [DATA_W-1:0]  y_rdata;

    reg signed [DATA_W-1:0]   expected_mem [0:Y_DEPTH-1];

    integer total_errors;
    integer align_errors;
    integer write_count;
    integer cycle_cnt;

    pw_accel_top #(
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
        .y_raddr    (y_raddr),
        .y_rdata    (y_rdata)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    always @(posedge clk) begin
        if (rst_n) begin
            if (dut.y_we !== dut.req_out_valid) begin
                if (align_errors < 10) begin
                    $display("[FAIL][ALIGN] Cycle %0d: y_we (%b) != req_out_valid (%b)",
                             cycle_cnt, dut.y_we, dut.req_out_valid);
                end
                align_errors = align_errors + 1;
            end
            if (dut.y_we) begin
                write_count = write_count + 1;
            end
            cycle_cnt = cycle_cnt + 1;
        end
    end

    task do_reset;
        begin
            rst_n       = 1'b0;
            start       = 1'b0;
            cfg_cin     = 7'd0;
            cfg_cout    = 8'd0;
            cfg_len     = 10'd0;
            cfg_zp_out  = -8'sd128;
            cfg_qmin    = -8'sd128;
            cfg_qmax    = 8'sd127;
            y_raddr     = {Y_ADDR_W{1'b0}};
            write_count = 0;
            cycle_cnt   = 0;
            repeat (4) @(posedge clk);
            rst_n = 1'b1;
            repeat (2) @(posedge clk);
        end
    endtask

    task run_layer;
        input [255:0] label;
        input integer t_len;
        input integer t_cin;
        input integer t_cout;
        input signed [DATA_W-1:0] t_zp;
        input signed [DATA_W-1:0] t_qmin;
        input signed [DATA_W-1:0] t_qmax;
        input [1023:0] f_x;
        input [1023:0] f_w;
        input [1023:0] f_bias;
        input [1023:0] f_mult;
        input [1023:0] f_rshift;
        input [1023:0] f_exp;
        input integer show_first_samples;

        integer i;
        integer n_out;
        integer layer_err;
        integer start_cyc;
        integer run_cycles;
        begin
            $display("------------------------------------------------------------");
            $display("[TEST] TOP %0s (L=%0d, Cin=%0d, Cout=%0d)",
                     label, t_len, t_cin, t_cout);

            do_reset();

            $readmemh(f_x,      dut.u_mem.x_mem);
            $readmemh(f_w,      dut.u_mem.w_mem);
            $readmemh(f_bias,   dut.u_mem.bias_mem);
            $readmemh(f_mult,   dut.u_mem.mult_mem);
            $readmemh(f_rshift, dut.u_mem.rshift_mem);
            $readmemh(f_exp,    expected_mem);

            cfg_len    = t_len[9:0];
            cfg_cin    = t_cin[6:0];
            cfg_cout   = t_cout[7:0];
            cfg_zp_out = t_zp;
            cfg_qmin   = t_qmin;
            cfg_qmax   = t_qmax;

            start_cyc = cycle_cnt;
            @(negedge clk); start = 1'b1;
            @(posedge clk);
            @(negedge clk); start = 1'b0;

            wait (done === 1'b1);
            run_cycles = cycle_cnt - start_cyc;
            @(posedge clk);

            n_out     = t_len * t_cout;
            layer_err = 0;

            if (write_count !== n_out) begin
                $display("[FAIL] %0s: jumlah write=%0d != expected=%0d",
                         label, write_count, n_out);
                layer_err = layer_err + 1;
            end

            for (i = 0; i < n_out; i = i + 1) begin
                @(negedge clk);
                y_raddr = i[Y_ADDR_W-1:0];
                @(posedge clk);
                #1;
                if (show_first_samples && (i < 2)) begin
                    $display("  sample (t=0,co=%0d): y=%0d (0x%02h) exp=%0d (0x%02h)",
                             i, y_rdata, y_rdata, expected_mem[i], expected_mem[i]);
                end
                if (y_rdata !== expected_mem[i]) begin
                    if (layer_err < 10) begin
                        $display("[FAIL] %0s idx=%0d (t=%0d,co=%0d): got=%0d (0x%02h) exp=%0d (0x%02h)",
                                 label, i, i / t_cout, i % t_cout,
                                 y_rdata, y_rdata, expected_mem[i], expected_mem[i]);
                    end
                    layer_err = layer_err + 1;
                end
            end

            if (layer_err == 0) begin
                $display("[PASS] TOP %0s | %0d/%0d COCOK BIT-EXACT (0 selisih) | cycles=%0d (ideal MAC=%0d)",
                         label, n_out, n_out, run_cycles, t_len * t_cin * t_cout);
            end else begin
                $display("[FAIL] TOP %0s | %0d selisih dari %0d nilai",
                         label, layer_err, n_out);
                total_errors = total_errors + layer_err;
            end
        end
    endtask

    initial begin
        total_errors = 0;
        align_errors = 0;

        run_layer(
            "PW1_op7", 625, 16, 32, -8'sd128, -8'sd128, 8'sd127,
            {HEX_BASE, "/pw_op7/x.hex"},
            {HEX_BASE, "/pw_op7/w.hex"},
            {HEX_BASE, "/pw_op7/bias.hex"},
            {HEX_BASE, "/pw_op7/mult.hex"},
            {HEX_BASE, "/pw_op7/rshift.hex"},
            {HEX_BASE, "/pw_op7/expected.hex"},
            1
        );

        run_layer(
            "PW2_op16", 312, 32, 64, -8'sd128, -8'sd128, 8'sd127,
            {HEX_BASE, "/pw_op16/x.hex"},
            {HEX_BASE, "/pw_op16/w.hex"},
            {HEX_BASE, "/pw_op16/bias.hex"},
            {HEX_BASE, "/pw_op16/mult.hex"},
            {HEX_BASE, "/pw_op16/rshift.hex"},
            {HEX_BASE, "/pw_op16/expected.hex"},
            0
        );

        run_layer(
            "PW3_op25", 156, 64, 128, -8'sd128, -8'sd128, 8'sd127,
            {HEX_BASE, "/pw_op25/x.hex"},
            {HEX_BASE, "/pw_op25/w.hex"},
            {HEX_BASE, "/pw_op25/bias.hex"},
            {HEX_BASE, "/pw_op25/mult.hex"},
            {HEX_BASE, "/pw_op25/rshift.hex"},
            {HEX_BASE, "/pw_op25/expected.hex"},
            0
        );

        total_errors = total_errors + align_errors;
        $display("============================================================");
        if (total_errors == 0) begin
            $display("TOP-LEVEL LULUS! Total error = 0 (align_errors = 0, BIT-EXACT 100%%)");
        end else begin
            $display("TOP-LEVEL GAGAL! Total error = %0d (align_errors = %0d)",
                     total_errors, align_errors);
        end
        $display("============================================================");
        $finish;
    end

endmodule
