`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// tb_pw_requant - testbench self-checking untuk pw_requant (Orang 1, Langkah 5)
//
// Dua jenis uji dalam satu kali jalan:
//   A. Vektor unit  : reports/hex/requant_unit/{a,b}/  (dibuat tools/gen_requant_vectors.py)
//   B. Layer penuh  : reports/hex/pw_op7, pw_op16, pw_op25
//        acc dihitung secara perilaku dari x, w, bias; lalu requant oleh DUT
//        dan dibandingkan dengan expected.hex.
// Folder yang tidak ada akan dilewati (SKIP). Lulus bila selisih = 0 dan
// minimal satu set dijalankan.
//
// Lokasi hex: default "reports/hex/" (relatif terhadap folder tempat simulasi
// dijalankan). Ganti dengan plusarg:  +ROOT=C:/path/ke/reports/hex/
// (harus diakhiri garis miring). Di Vivado xsim: -testplusarg ROOT=...
// -----------------------------------------------------------------------------
module tb_pw_requant;

    localparam ACC_W   = 32;
    localparam REQ_LAT = 8;       // harus sama dengan REQ_LAT di pw_requant.v
    localparam N_MAX   = 32768;

    reg clk   = 1'b0;
    reg rst_n = 1'b0;
    always #5 clk = ~clk;         // 100 MHz

    reg                     in_valid  = 1'b0;
    reg  signed [ACC_W-1:0] acc_in    = 0;
    reg  signed [31:0]      mult_in   = 0;
    reg         [4:0]       rshift_in = 0;
    reg  signed [7:0]       zp_out    = 0;
    reg  signed [7:0]       qmin      = 0;
    reg  signed [7:0]       qmax      = 0;
    wire                    out_valid;
    wire signed [7:0]       y_out;

    pw_requant #(.ACC_W(ACC_W)) dut (
        .clk(clk), .rst_n(rst_n),
        .in_valid(in_valid), .acc_in(acc_in), .mult_in(mult_in),
        .rshift_in(rshift_in), .zp_out(zp_out), .qmin(qmin), .qmax(qmax),
        .out_valid(out_valid), .y_out(y_out)
    );

    // ---------------------------------------------------------------- scoreboard
    integer cycle = 0;
    always @(posedge clk) cycle <= cycle + 1;

    reg signed [7:0] exp_q [0:N_MAX-1];   // nilai benar, urut sesuai masukan
    integer          in_cyc [0:N_MAX-1];  // clock saat masukan disampling DUT
    integer drv_cnt = 0;                  // jumlah masukan yang dikirim
    integer smp_cnt = 0;                  // jumlah masukan yang sudah disampling
    integer out_cnt = 0;                  // jumlah keluaran yang diterima
    integer errors = 0;                   // selisih nilai
    integer lat_errors = 0;               // selisih latensi
    integer first_err_shown = 0;

    always @(posedge clk) begin
        if (rst_n && in_valid) begin
            in_cyc[smp_cnt] = cycle;
            smp_cnt = smp_cnt + 1;
        end
        if (out_valid) begin
            if (out_cnt >= smp_cnt) begin
                $display("  ERROR: out_valid tanpa masukan (out_cnt=%0d)", out_cnt);
                errors = errors + 1;
            end else begin
                if (y_out !== exp_q[out_cnt]) begin
                    errors = errors + 1;
                    if (first_err_shown < 5) begin
                        first_err_shown = first_err_shown + 1;
                        $display("  SELISIH #%0d: y_out=%0d, diharapkan=%0d",
                                 out_cnt, y_out, exp_q[out_cnt]);
                    end
                end
                if ((cycle - in_cyc[out_cnt]) != REQ_LAT) begin
                    lat_errors = lat_errors + 1;
                    if (lat_errors <= 5)
                        $display("  LATENSI #%0d: %0d clock, diharapkan %0d",
                                 out_cnt, cycle - in_cyc[out_cnt], REQ_LAT);
                end
            end
            out_cnt = out_cnt + 1;
        end
    end

    // ---------------------------------------------------------------- driver
    task drive_one(input signed [ACC_W-1:0] a, input signed [31:0] m,
                   input [4:0] r, input signed [7:0] e);
    begin
        @(negedge clk);
        exp_q[drv_cnt] = e;
        drv_cnt   = drv_cnt + 1;
        in_valid  = 1'b1;
        acc_in    = a;
        mult_in   = m;
        rshift_in = r;
    end
    endtask

    // saat tidak valid, data masukan sengaja diisi acak (DUT harus mengabaikan)
    task idle(input integer n);
        integer i;
    begin
        for (i = 0; i < n; i = i + 1) begin
            @(negedge clk);
            in_valid  = 1'b0;
            acc_in    = $random;
            mult_in   = $random;
            rshift_in = $random;
        end
    end
    endtask

    task finish_set(input integer n_expected);
    begin
        idle(REQ_LAT + 4);
        if (out_cnt != n_expected) begin
            $display("  ERROR: keluaran %0d dari %0d", out_cnt, n_expected);
            errors = errors + 1;
        end
    end
    endtask

    task reset_counters;
    begin
        drv_cnt = 0; smp_cnt = 0; out_cnt = 0;
        errors = 0; lat_errors = 0; first_err_shown = 0;
    end
    endtask

    // ---------------------------------------------------------------- data uji
    reg [8*256-1:0] root;
    reg [8*512-1:0] path;
    integer fd;

    // A. vektor unit
    reg        [31:0] cfg_mem  [0:3];
    reg        [31:0] acc_mem  [0:N_MAX-1];
    reg        [31:0] mult_mem [0:N_MAX-1];
    reg        [7:0]  rsh_mem  [0:N_MAX-1];
    reg signed [7:0]  expu_mem [0:N_MAX-1];

    // B. layer pointwise
    reg signed [7:0]  x_mem  [0:10239];
    reg signed [7:0]  w_mem  [0:8191];
    reg signed [31:0] bias_l [0:127];
    reg signed [31:0] mult_l [0:127];
    reg        [7:0]  rsh_l  [0:127];
    reg signed [7:0]  exp_l  [0:20479];

    integer total_errors = 0;
    integer sets_run = 0;
    integer sets_fail = 0;

    task run_unit_set(input [8*8-1:0] name);
        integer n, i;
    begin
        $sformat(path, "%0srequant_unit/%0s/cfg.hex", root, name);
        fd = $fopen(path, "r");
        if (fd == 0) begin
            $display("SKIP  unit %0s (tidak ada: %0s)", name, path);
        end else begin
            $fclose(fd);
            $readmemh(path, cfg_mem);
            n      = cfg_mem[0];
            $sformat(path, "%0srequant_unit/%0s/acc.hex", root, name);      $readmemh(path, acc_mem, 0, n-1);
            $sformat(path, "%0srequant_unit/%0s/mult.hex", root, name);     $readmemh(path, mult_mem, 0, n-1);
            $sformat(path, "%0srequant_unit/%0s/rshift.hex", root, name);   $readmemh(path, rsh_mem, 0, n-1);
            $sformat(path, "%0srequant_unit/%0s/expected.hex", root, name); $readmemh(path, expu_mem, 0, n-1);
            zp_out = cfg_mem[1][7:0];
            qmin   = cfg_mem[2][7:0];
            qmax   = cfg_mem[3][7:0];
            reset_counters;
            $display("RUN   unit %0s: N=%0d zp_out=%0d qmin=%0d qmax=%0d", name, n, zp_out, qmin, qmax);
            for (i = 0; i < n; i = i + 1) begin
                if (($random & 15) == 0) idle(1 + ($random & 3));
                drive_one(acc_mem[i], mult_mem[i], rsh_mem[i][4:0], expu_mem[i]);
            end
            finish_set(n);
            sets_run = sets_run + 1;
            if (errors != 0 || lat_errors != 0) sets_fail = sets_fail + 1;
            total_errors = total_errors + errors + lat_errors;
            $display("%0s unit %0s: selisih=%0d, salah latensi=%0d",
                     (errors == 0 && lat_errors == 0) ? "PASS " : "FAIL ", name, errors, lat_errors);
        end
    end
    endtask

    task run_layer(input integer op, input integer L, input integer CIN, input integer COUT);
        integer t, co, ci, n;
        integer acc_v;
    begin
        $sformat(path, "%0spw_op%0d/expected.hex", root, op);
        fd = $fopen(path, "r");
        if (fd == 0) begin
            $display("SKIP  layer op%0d (tidak ada: %0s)", op, path);
        end else begin
            $fclose(fd);
            $readmemh(path, exp_l, 0, L*COUT-1);
            $sformat(path, "%0spw_op%0d/x.hex", root, op);      $readmemh(path, x_mem, 0, L*CIN-1);
            $sformat(path, "%0spw_op%0d/w.hex", root, op);      $readmemh(path, w_mem, 0, COUT*CIN-1);
            $sformat(path, "%0spw_op%0d/bias.hex", root, op);   $readmemh(path, bias_l, 0, COUT-1);
            $sformat(path, "%0spw_op%0d/mult.hex", root, op);   $readmemh(path, mult_l, 0, COUT-1);
            $sformat(path, "%0spw_op%0d/rshift.hex", root, op); $readmemh(path, rsh_l, 0, COUT-1);
            zp_out = -8'sd128; qmin = -8'sd128; qmax = 8'sd127;   // sama dengan params.vh
            n = L * COUT;
            reset_counters;
            $display("RUN   layer op%0d: L=%0d Cin=%0d Cout=%0d (%0d nilai)", op, L, CIN, COUT, n);
            for (t = 0; t < L; t = t + 1) begin
                for (co = 0; co < COUT; co = co + 1) begin
                    acc_v = bias_l[co];
                    for (ci = 0; ci < CIN; ci = ci + 1)
                        acc_v = acc_v + x_mem[t*CIN + ci] * w_mem[co*CIN + ci];
                    if (($random & 31) == 0) idle(1);
                    drive_one(acc_v, mult_l[co], rsh_l[co][4:0], exp_l[t*COUT + co]);
                end
            end
            finish_set(n);
            sets_run = sets_run + 1;
            if (errors != 0 || lat_errors != 0) sets_fail = sets_fail + 1;
            total_errors = total_errors + errors + lat_errors;
            $display("%0s layer op%0d: selisih=%0d dari %0d, salah latensi=%0d",
                     (errors == 0 && lat_errors == 0) ? "PASS " : "FAIL ", op, errors, n, lat_errors);
        end
    end
    endtask

    // ---------------------------------------------------------------- utama
    initial begin
        root = "reports/hex/";
        if ($value$plusargs("ROOT=%s", root)) ;
        $display("tb_pw_requant: ROOT=%0s, REQ_LAT=%0d", root, REQ_LAT);

        rst_n = 1'b0;
        repeat (5) @(negedge clk);
        rst_n = 1'b1;
        repeat (2) @(negedge clk);

        run_unit_set("a");
        run_unit_set("b");
        run_layer(7,  625, 16,  32);
        run_layer(16, 312, 32,  64);
        run_layer(25, 156, 64, 128);

        $display("------------------------------------------------------------");
        if (sets_run == 0)
            $display("HASIL: TIDAK ADA DATA. Periksa +ROOT dan folder reports/hex/.");
        else if (total_errors == 0)
            $display("HASIL: LULUS. %0d set dijalankan, 0 selisih.", sets_run);
        else
            $display("HASIL: GAGAL. %0d dari %0d set bermasalah, total %0d selisih.",
                     sets_fail, sets_run, total_errors);
        $finish;
    end

    // pengaman agar simulasi tidak menggantung
    initial begin
        #200000000;
        $display("HASIL: GAGAL (timeout simulasi).");
        $finish;
    end

endmodule
