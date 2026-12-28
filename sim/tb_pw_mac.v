`timescale 1ns/1ps

// Vivado: add rtl/pw_mac_array.v and this simulation source. Select one layer
// with xvlog -i reports/hex/pw_op7 (or pw_op16 / pw_op25) for params.vh.
// For xsim, pass -testplusarg "HEX_DIR=<absolute path to the same folder>".
module tb_pw_mac #(parameter integer P = 1);
    `include "params.vh"

    reg clk = 0;
    always #5 clk = ~clk;
    reg rst_n = 0, in_valid = 0, first_ci = 0, last_ci = 0;
    reg signed [7:0] x_in = 0;
    reg [P*8-1:0] w_in = 0;
    reg [P*32-1:0] bias_in = 0;
    wire acc_valid, acc_busy;
    wire signed [31:0] acc_out;

    pw_mac_array #(.P(P), .ACC_W(32)) dut (
        .clk(clk), .rst_n(rst_n), .in_valid(in_valid),
        .first_ci(first_ci), .last_ci(last_ci),
        .x_in(x_in), .w_in(w_in), .bias_in(bias_in),
        .acc_valid(acc_valid), .acc_out(acc_out), .acc_busy(acc_busy)
    );

    reg signed [7:0] activations [0:PW_L*PW_CIN-1];
    reg signed [7:0] weights [0:PW_COUT*PW_CIN-1];
    reg signed [31:0] biases [0:PW_COUT-1];
    reg [8*1024-1:0] hex_dir;
    integer t, co, ci, lane, sample, weight, results;
    integer expected [0:P-1];

    // Sample after the nonblocking register updates. The driver changes inputs
    // after this check, leaving them stable for the next rising edge.
    task check_edge;
        input want_valid;
        input want_busy;
        input check_data;
        input signed [31:0] want_data;
        begin
            @(posedge clk);
            #1;
            if (acc_valid !== want_valid || acc_busy !== want_busy ||
                (check_data && acc_out !== want_data))
                $fatal(1, "t=%0d co=%0d ci=%0d: valid,busy,acc=%b,%b,%0d expected=%b,%b,%0d",
                       t, co, ci, acc_valid, acc_busy, acc_out, want_valid, want_busy, want_data);
        end
    endtask

    initial begin
        if (!$value$plusargs("HEX_DIR=%s", hex_dir)) begin
            case (PW_CIN)
                16: hex_dir = "reports/hex/pw_op7";
                32: hex_dir = "reports/hex/pw_op16";
                64: hex_dir = "reports/hex/pw_op25";
            endcase
        end
        $readmemh({hex_dir, "/x.hex"}, activations);
        $readmemh({hex_dir, "/w.hex"}, weights);
        $readmemh({hex_dir, "/bias.hex"}, biases);
        if (PW_COUT % P != 0)
            $fatal(1, "This layer test requires complete groups of P output channels.");

        check_edge(0, 0, 1, 0);
        rst_n = 1;
        in_valid = 1;
        first_ci = 1;
        last_ci = 1;
        x_in = -128;
        w_in = {P{8'h80}};
        bias_in = {P{32'hffff_ffff}};
        check_edge(1, P > 1, 1, 16383);
        // Reset wins even with valid input or queued output lanes.
        rst_n = 0;
        check_edge(0, 0, 1, 0);
        rst_n = 1;
        results = 0;

        for (t = 0; t < PW_L; t = t + 1) begin
            for (co = 0; co < PW_COUT; co = co + P) begin
                for (lane = 0; lane < P; lane = lane + 1) begin
                    bias_in[lane*32 +: 32] = biases[co+lane];
                    expected[lane] = biases[co+lane];
                end
                for (ci = 0; ci < PW_CIN; ci = ci + 1) begin
                    if (t == 0 && ci == 1) begin
                        // Invalid first/last markers must neither restart nor finish a sum.
                        in_valid = 0;
                        first_ci = 1;
                        last_ci = 1;
                        check_edge(0, 0, P == 1, expected[0]);
                    end
                    in_valid = 1;
                    first_ci = (ci == 0);
                    last_ci = (ci == PW_CIN-1);
                    x_in = activations[t*PW_CIN+ci];
                    sample = x_in;
                    for (lane = 0; lane < P; lane = lane + 1) begin
                        weight = weights[(co+lane)*PW_CIN+ci];
                        w_in[lane*8 +: 8] = weight;
                        expected[lane] = expected[lane] + sample * weight;
                        if (^expected[lane] === 1'bx)
                            $fatal(1, "Missing hex data at t=%0d co=%0d ci=%0d", t, co+lane, ci);
                    end
                    check_edge(last_ci, last_ci && P > 1, P == 1 || last_ci, expected[0]);
                end
                // Present a conflicting transaction while busy. The bank must
                // preserve the remaining lanes in ascending channel order.
                in_valid = 1;
                first_ci = 1;
                last_ci = 1;
                x_in = 127;
                w_in = {P{8'h7f}};
                for (lane = 1; lane < P; lane = lane + 1)
                    check_edge(1, lane < P-1, 1, expected[lane]);
                results = results + P;
            end
        end
        in_valid = 0;
        check_edge(0, 0, 0, 0);
        $display("PASS pw_mac_array P=%0d Cin=%0d Cout=%0d results=%0d mismatches=0",
                 P, PW_CIN, PW_COUT, results);
        $finish;
    end
endmodule
