`timescale 1ns / 1ps

module tb_pw_ctrl_mem;

    localparam integer MEM_LAT   = 1;
    localparam integer MAC_LAT   = 1;
    localparam integer REQ_LAT   = 2;
    localparam integer X_ADDR_W  = 14;
    localparam integer W_ADDR_W  = 13;
    localparam integer P_ADDR_W  = 7;
    localparam integer Y_ADDR_W  = 15;
    localparam integer DATA_W    = 8;
    localparam integer ACC_W     = 32;
    localparam integer Y_DEPTH   = 20480;

    // Ubah HEX_BASE jika menjalankan dari subfolder simulasi Vivado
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

    wire [X_ADDR_W-1:0]       x_addr;
    wire [W_ADDR_W-1:0]       w_addr;
    wire [P_ADDR_W-1:0]       p_addr;

    wire signed [DATA_W-1:0]  x_rdata;
    wire signed [DATA_W-1:0]  w_rdata;
    wire signed [ACC_W-1:0]   bias_rdata;
    wire signed [31:0]        mult_rdata;
    wire [7:0]                rshift_rdata;

    wire signed [31:0]        mult_in;
    wire [4:0]                rshift_in;
    wire                      valid_in;
    wire                      first_ci;
    wire                      last_ci;

    wire signed [DATA_W-1:0]  zp_out;
    wire signed [DATA_W-1:0]  qmin;
    wire signed [DATA_W-1:0]  qmax;

    wire                      y_we;
    wire [Y_ADDR_W-1:0]       y_addr;
    wire signed [DATA_W-1:0]  y_wdata;

    reg  [Y_ADDR_W-1:0]       y_raddr;
    wire signed [DATA_W-1:0]  y_rdata;

    reg signed [DATA_W-1:0]   expected_mem [0:Y_DEPTH-1];

    integer total_errors;
    integer proto_errors;
    integer write_count;
    integer cycle_cnt;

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
        .Y_DEPTH  (Y_DEPTH),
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
        .y_we         (y_we),
        .y_addr       (y_addr),
        .y_wdata      (y_wdata),
        .y_raddr      (y_raddr),
        .y_rdata      (y_rdata)
    );

    // Behavioral stub MAC (MAC_LAT = 1) untuk uji mandiri Modul 3
    reg signed [ACC_W-1:0] stub_acc_reg;
    reg                    stub_acc_valid;
    reg signed [ACC_W-1:0] stub_acc_out;

    wire signed [ACC_W-1:0] stub_prod_xw;
    wire signed [ACC_W-1:0] stub_acc_base;
    wire signed [ACC_W-1:0] stub_acc_next;

    assign stub_prod_xw  = x_rdata * w_rdata;
    assign stub_acc_base = first_ci ? bias_rdata : stub_acc_reg;
    assign stub_acc_next = stub_acc_base + stub_prod_xw;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            stub_acc_reg   <= 32'sd0;
            stub_acc_valid <= 1'b0;
            stub_acc_out   <= 32'sd0;
        end else begin
            stub_acc_valid <= 1'b0;
            if (valid_in) begin
                stub_acc_reg <= stub_acc_next;
                if (last_ci) begin
                    stub_acc_valid <= 1'b1;
                    stub_acc_out   <= stub_acc_next;
                end
            end
        end
    end

    // Behavioral stub Requant (REQ_LAT = 2, meniru kernel referensi TFLite)
    function signed [DATA_W-1:0] requant_ref;
        input signed [ACC_W-1:0]  f_acc;
        input signed [31:0]       f_mult;
        input [4:0]               f_rshift;
        input signed [DATA_W-1:0] f_zp_out;
        input signed [DATA_W-1:0] f_qmin;
        input signed [DATA_W-1:0] f_qmax;

        reg signed [63:0] prod;
        reg signed [63:0] nudge;
        reg signed [63:0] num;
        reg signed [63:0] hi;
        reg signed [63:0] mask;
        reg signed [63:0] rem;
        reg signed [63:0] thr;
        reg signed [63:0] rq;
        reg signed [63:0] tmp;
        begin
            prod  = $signed(f_acc) * $signed(f_mult);
            nudge = (prod >= 64'sd0) ? 64'sd1073741824 : -64'sd1073741823;
            num   = prod + nudge;
            if (num >= 64'sd0) begin
                hi = num >>> 31;
            end else begin
                hi = -((-num) >>> 31);
            end
            if (f_rshift == 5'd0) begin
                rq = hi;
            end else begin
                mask = (64'sd1 <<< f_rshift) - 64'sd1;
                rem  = hi & mask;
                thr  = (mask >>> 1) + ((hi < 64'sd0) ? 64'sd1 : 64'sd0);
                rq   = (hi >>> f_rshift) + ((rem > thr) ? 64'sd1 : 64'sd0);
            end
            tmp = rq + $signed(f_zp_out);
            if (tmp < $signed(f_qmin)) begin
                requant_ref = f_qmin;
            end else if (tmp > $signed(f_qmax)) begin
                requant_ref = f_qmax;
            end else begin
                requant_ref = tmp[7:0];
            end
        end
    endfunction

    reg                     req_v_pipe [0:REQ_LAT-1];
    reg signed [DATA_W-1:0] req_y_pipe [0:REQ_LAT-1];
    wire                    stub_out_valid;
    integer                 rp;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (rp = 0; rp < REQ_LAT; rp = rp + 1) begin
                req_v_pipe[rp] <= 1'b0;
                req_y_pipe[rp] <= 8'sd0;
            end
        end else begin
            req_v_pipe[0] <= stub_acc_valid;
            req_y_pipe[0] <= stub_acc_valid ?
                             requant_ref(stub_acc_out, mult_in, rshift_in, zp_out, qmin, qmax) :
                             8'sd0;
            for (rp = 1; rp < REQ_LAT; rp = rp + 1) begin
                req_v_pipe[rp] <= req_v_pipe[rp-1];
                req_y_pipe[rp] <= req_y_pipe[rp-1];
            end
        end
    end

    assign stub_out_valid = req_v_pipe[REQ_LAT-1];
    assign y_wdata        = req_y_pipe[REQ_LAT-1];

    always @(posedge clk) begin
        if (rst_n) begin
            if (y_we !== stub_out_valid) begin
                $display("[FAIL][PROTO] Cycle %0d: y_we (%b) != stub_out_valid (%b)",
                         cycle_cnt, y_we, stub_out_valid);
                proto_errors = proto_errors + 1;
            end
            if (y_we) begin
                write_count = write_count + 1;
            end
            cycle_cnt = cycle_cnt + 1;
        end
    end

    initial clk = 1'b0;
    always #5 clk = ~clk;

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

    task run_protocol_test;
        input integer t_len;
        input integer t_cin;
        input integer t_cout;
        input [255:0] label;

        integer idx;
        integer exp_t, exp_co, exp_ci;
        integer exp_x_addr, exp_w_addr, exp_p_addr, exp_y_addr;
        integer start_cyc;
        integer local_err;
        reg [X_ADDR_W-1:0] prev_x_addr;
        reg [W_ADDR_W-1:0] prev_w_addr;
        reg [P_ADDR_W-1:0] prev_p_addr;
        reg                prev_req_valid;
        reg [P_ADDR_W-1:0] co_pipe_param [0:MEM_LAT+MAC_LAT-1];
        reg [Y_ADDR_W-1:0] exp_y_pipe    [0:MEM_LAT+MAC_LAT+REQ_LAT-1];
        reg                exp_we_pipe   [0:MEM_LAT+MAC_LAT+REQ_LAT-1];
        integer p;
        begin
            local_err = 0;
            $display("------------------------------------------------------------");
            $display("[TEST] %0s (L=%0d, Cin=%0d, Cout=%0d)", label, t_len, t_cin, t_cout);

            do_reset();

            for (idx = 0; idx < t_len * t_cin; idx = idx + 1) begin
                u_mem.x_mem[idx] = (idx % 127) - 63;
            end
            for (idx = 0; idx < t_cout * t_cin; idx = idx + 1) begin
                u_mem.w_mem[idx] = ((idx * 3) % 127) - 63;
            end
            for (idx = 0; idx < t_cout; idx = idx + 1) begin
                u_mem.bias_mem[idx]   = idx * 10 - 15;
                u_mem.mult_mem[idx]   = 32'sd1500000000 + (idx * 32'sd1000000);
                u_mem.rshift_mem[idx] = (idx % 7) + 1;
            end
            for (idx = 0; idx < t_len * t_cout; idx = idx + 1) begin
                u_mem.y_mem[idx] = 8'sd0;
            end

            cfg_len    = t_len[9:0];
            cfg_cin    = t_cin[6:0];
            cfg_cout   = t_cout[7:0];
            cfg_zp_out = -8'sd128;
            cfg_qmin   = -8'sd128;
            cfg_qmax   = 8'sd127;

            @(negedge clk);
            start = 1'b1;
            @(posedge clk);
            @(negedge clk);
            start = 1'b0;

            exp_t      = 0;
            exp_co     = 0;
            exp_ci     = 0;
            exp_y_addr = 0;
            start_cyc  = cycle_cnt;

            prev_req_valid = 1'b0;
            prev_x_addr    = 0;
            prev_w_addr    = 0;
            prev_p_addr    = 0;
            for (p = 0; p < MEM_LAT + MAC_LAT; p = p + 1) begin
                co_pipe_param[p] = 0;
            end
            for (p = 0; p < MEM_LAT + MAC_LAT + REQ_LAT; p = p + 1) begin
                exp_y_pipe[p]  = 0;
                exp_we_pipe[p] = 1'b0;
            end

            while (!done) begin
                #1;
                if (prev_req_valid) begin
                    if (x_rdata !== u_mem.x_mem[prev_x_addr]) begin
                        $display("[FAIL] x_rdata geser/salah! got=%0d exp=%0d (addr=%0d)",
                                 x_rdata, u_mem.x_mem[prev_x_addr], prev_x_addr);
                        local_err = local_err + 1;
                    end
                    if (w_rdata !== u_mem.w_mem[prev_w_addr]) begin
                        $display("[FAIL] w_rdata geser/salah! got=%0d exp=%0d (addr=%0d)",
                                 w_rdata, u_mem.w_mem[prev_w_addr], prev_w_addr);
                        local_err = local_err + 1;
                    end
                    if (bias_rdata !== u_mem.bias_mem[prev_p_addr]) begin
                        $display("[FAIL] bias_rdata geser/salah! got=%0d exp=%0d (p_addr=%0d)",
                                 bias_rdata, u_mem.bias_mem[prev_p_addr], prev_p_addr);
                        local_err = local_err + 1;
                    end
                end

                if (stub_acc_valid) begin
                    if (mult_in !== u_mem.mult_mem[co_pipe_param[MEM_LAT+MAC_LAT-1]]) begin
                        $display("[FAIL] mult_in tidak sejajar co=%0d! got=%0d exp=%0d",
                                 co_pipe_param[MEM_LAT+MAC_LAT-1], mult_in,
                                 u_mem.mult_mem[co_pipe_param[MEM_LAT+MAC_LAT-1]]);
                        local_err = local_err + 1;
                    end
                    if (rshift_in !== u_mem.rshift_mem[co_pipe_param[MEM_LAT+MAC_LAT-1]][4:0]) begin
                        $display("[FAIL] rshift_in tidak sejajar co=%0d! got=%0d exp=%0d",
                                 co_pipe_param[MEM_LAT+MAC_LAT-1], rshift_in,
                                 u_mem.rshift_mem[co_pipe_param[MEM_LAT+MAC_LAT-1]][4:0]);
                        local_err = local_err + 1;
                    end
                end

                if (y_we !== exp_we_pipe[MEM_LAT+MAC_LAT+REQ_LAT-1]) begin
                    $display("[FAIL] y_we mismatch! got=%b exp=%b",
                             y_we, exp_we_pipe[MEM_LAT+MAC_LAT+REQ_LAT-1]);
                    local_err = local_err + 1;
                end
                if (y_we && (y_addr !== exp_y_pipe[MEM_LAT+MAC_LAT+REQ_LAT-1])) begin
                    $display("[FAIL] y_addr mismatch! got=%0d exp=%0d",
                             y_addr, exp_y_pipe[MEM_LAT+MAC_LAT+REQ_LAT-1]);
                    local_err = local_err + 1;
                end

                if (exp_t < t_len) begin
                    exp_x_addr = exp_t * t_cin + exp_ci;
                    exp_w_addr = exp_co * t_cin + exp_ci;
                    exp_p_addr = exp_co;
                    if (x_addr !== exp_x_addr[X_ADDR_W-1:0] ||
                        w_addr !== exp_w_addr[W_ADDR_W-1:0] ||
                        p_addr !== exp_p_addr[P_ADDR_W-1:0]) begin
                        $display("[FAIL] addr mismatch (t=%0d,co=%0d,ci=%0d): x=%0d/%0d w=%0d/%0d p=%0d/%0d",
                                 exp_t, exp_co, exp_ci,
                                 x_addr, exp_x_addr, w_addr, exp_w_addr, p_addr, exp_p_addr);
                        local_err = local_err + 1;
                    end
                    if (!busy) begin
                        $display("[FAIL] busy harus 1 saat S_RUN!");
                        local_err = local_err + 1;
                    end

                    prev_req_valid = 1'b1;
                    prev_x_addr    = x_addr;
                    prev_w_addr    = w_addr;
                    prev_p_addr    = p_addr;

                    for (p = MEM_LAT + MAC_LAT - 1; p > 0; p = p - 1)
                        co_pipe_param[p] = co_pipe_param[p-1];
                    co_pipe_param[0] = exp_co[P_ADDR_W-1:0];

                    for (p = MEM_LAT + MAC_LAT + REQ_LAT - 1; p > 0; p = p - 1) begin
                        exp_y_pipe[p]  = exp_y_pipe[p-1];
                        exp_we_pipe[p] = exp_we_pipe[p-1];
                    end
                    exp_y_pipe[0]  = exp_y_addr[Y_ADDR_W-1:0];
                    exp_we_pipe[0] = (exp_ci == t_cin - 1);

                    if (exp_ci == t_cin - 1) begin
                        exp_ci     = 0;
                        exp_y_addr = exp_y_addr + 1;
                        if (exp_co == t_cout - 1) begin
                            exp_co = 0;
                            exp_t  = exp_t + 1;
                        end else begin
                            exp_co = exp_co + 1;
                        end
                    end else begin
                        exp_ci = exp_ci + 1;
                    end
                end else begin
                    prev_req_valid = 1'b0;
                    for (p = MEM_LAT + MAC_LAT - 1; p > 0; p = p - 1)
                        co_pipe_param[p] = co_pipe_param[p-1];
                    co_pipe_param[0] = 0;

                    for (p = MEM_LAT + MAC_LAT + REQ_LAT - 1; p > 0; p = p - 1) begin
                        exp_y_pipe[p]  = exp_y_pipe[p-1];
                        exp_we_pipe[p] = exp_we_pipe[p-1];
                    end
                    exp_y_pipe[0]  = 0;
                    exp_we_pipe[0] = 1'b0;
                end

                @(posedge clk);
            end

            if (busy !== 1'b0) begin
                $display("[FAIL] busy harus 0 saat done!");
                local_err = local_err + 1;
            end
            if (write_count !== (t_len * t_cout)) begin
                $display("[FAIL] jumlah tulis y_mem=%0d, expected=%0d",
                         write_count, t_len * t_cout);
                local_err = local_err + 1;
            end

            if (local_err == 0) begin
                $display("[PASS] %0s | cycles=%0d | writes=%0d | 0 selisih protokol",
                         label, cycle_cnt - start_cyc, write_count);
            end else begin
                $display("[FAIL] %0s | %0d error protokol", label, local_err);
                total_errors = total_errors + local_err;
            end
        end
    endtask

    task run_zero_cfg_test;
        begin
            $display("------------------------------------------------------------");
            $display("[TEST] EDGE_ZERO_CFG (Cin=0)");
            do_reset();
            cfg_len  = 10'd4;
            cfg_cin  = 7'd0;
            cfg_cout = 8'd4;

            @(negedge clk); start = 1'b1;
            @(posedge clk);
            @(negedge clk); start = 1'b0;
            @(posedge clk);
            #1;
            if (done === 1'b1 && busy === 1'b0 && write_count === 0) begin
                $display("[PASS] EDGE_ZERO_CFG | langsung done tanpa write");
            end else begin
                $display("[FAIL] EDGE_ZERO_CFG | done=%b busy=%b writes=%0d",
                         done, busy, write_count);
                total_errors = total_errors + 1;
            end
        end
    endtask

    task run_golden_layer;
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

        integer i;
        integer n_out;
        integer layer_err;
        integer start_cyc;
        integer run_cycles;
        begin
            $display("------------------------------------------------------------");
            $display("[TEST] GOLDEN %0s (L=%0d, Cin=%0d, Cout=%0d)",
                     label, t_len, t_cin, t_cout);

            do_reset();

            $readmemh(f_x,      u_mem.x_mem);
            $readmemh(f_w,      u_mem.w_mem);
            $readmemh(f_bias,   u_mem.bias_mem);
            $readmemh(f_mult,   u_mem.mult_mem);
            $readmemh(f_rshift, u_mem.rshift_mem);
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
                if (y_rdata !== expected_mem[i]) begin
                    if (layer_err < 10) begin
                        $display("[FAIL] %0s idx=%0d (t=%0d, co=%0d): got=%0d (0x%02h) exp=%0d (0x%02h)",
                                 label, i, i / t_cout, i % t_cout,
                                 y_rdata, y_rdata, expected_mem[i], expected_mem[i]);
                    end
                    layer_err = layer_err + 1;
                end
            end

            if (layer_err == 0) begin
                $display("[PASS] GOLDEN %0s | %0d/%0d COCOK BIT-EXACT (0 selisih) | cycles=%0d (ideal MAC=%0d)",
                         label, n_out, n_out, run_cycles, t_len * t_cin * t_cout);
            end else begin
                $display("[FAIL] GOLDEN %0s | %0d selisih dari %0d nilai",
                         label, layer_err, n_out);
                total_errors = total_errors + layer_err;
            end
        end
    endtask

    initial begin
        total_errors = 0;
        proto_errors = 0;

        run_protocol_test(2, 4, 3, "PROTO_NORMAL");
        run_protocol_test(3, 1, 4, "PROTO_CIN1_BACK2BACK");
        run_zero_cfg_test();

        run_golden_layer(
            "PW1_op7", 625, 16, 32, -8'sd128, -8'sd128, 8'sd127,
            {HEX_BASE, "/pw_op7/x.hex"},
            {HEX_BASE, "/pw_op7/w.hex"},
            {HEX_BASE, "/pw_op7/bias.hex"},
            {HEX_BASE, "/pw_op7/mult.hex"},
            {HEX_BASE, "/pw_op7/rshift.hex"},
            {HEX_BASE, "/pw_op7/expected.hex"}
        );

        run_golden_layer(
            "PW2_op16", 312, 32, 64, -8'sd128, -8'sd128, 8'sd127,
            {HEX_BASE, "/pw_op16/x.hex"},
            {HEX_BASE, "/pw_op16/w.hex"},
            {HEX_BASE, "/pw_op16/bias.hex"},
            {HEX_BASE, "/pw_op16/mult.hex"},
            {HEX_BASE, "/pw_op16/rshift.hex"},
            {HEX_BASE, "/pw_op16/expected.hex"}
        );

        run_golden_layer(
            "PW3_op25", 156, 64, 128, -8'sd128, -8'sd128, 8'sd127,
            {HEX_BASE, "/pw_op25/x.hex"},
            {HEX_BASE, "/pw_op25/w.hex"},
            {HEX_BASE, "/pw_op25/bias.hex"},
            {HEX_BASE, "/pw_op25/mult.hex"},
            {HEX_BASE, "/pw_op25/rshift.hex"},
            {HEX_BASE, "/pw_op25/expected.hex"}
        );

        total_errors = total_errors + proto_errors;
        $display("============================================================");
        if (total_errors == 0) begin
            $display("SEMUA PENGUJIAN LULUS! Total error = 0 (BIT-EXACT 100%%)");
        end else begin
            $display("PENGUJIAN GAGAL! Total error = %0d (proto_errors = %0d)",
                     total_errors, proto_errors);
        end
        $display("============================================================");
        $finish;
    end

endmodule
