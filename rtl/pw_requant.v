`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// pw_requant - Unit Requantization & Aktivasi (Orang 1, proyek akselerator SpO2)
//
// Fungsi : int32 (akumulator + bias terlipat) -> int8, bit-exact dengan kernel
//          referensi TFLite. Aktivasi ReLU menyatu lewat batas bawah clamp (qmin).
//
// Langkah (lihat panduan Bagian 4.2):
//   1. prod = acc * mult                         (64 bit bertanda)
//   2. num  = prod + nudge                       (nudge = +2^30 jika prod >= 0,
//                                                 1 - 2^30 jika prod < 0)
//   3. hi   = num / 2^31, dibulatkan KE NOL      ((num + (num<0 ? 2^31-1 : 0)) >>> 31)
//   4. rq   = hi / 2^rshift, dibulatkan ke terdekat (gemmlowp RoundingDivideByPOT)
//   5. y    = clamp(rq + zp_out, qmin, qmax)
//
// Kontrak (Draf, Langkah 3 belum dikunci):
//   - Pipeline penuh, tanpa backpressure: satu data baru boleh masuk tiap clock.
//   - Latensi tetap REQ_LAT = 8 clock dari in_valid ke out_valid.
//   - mult_in dan rshift_in harus valid bersamaan dengan acc_in (saat in_valid = 1).
//   - zp_out, qmin, qmax adalah konfigurasi: harus stabil selama masih ada data
//     di dalam pipeline (dibaca langsung di tahap terakhir).
//   - Reset aktif-rendah sinkron. Hanya bit valid yang di-reset; register data
//     tidak di-reset (nilainya tidak dipakai selama valid = 0).
//   - ACC_W harus <= 32 (diperluas tanda ke 32 bit di dalam).
// -----------------------------------------------------------------------------
module pw_requant #(
    parameter ACC_W = 32
) (
    input  wire                    clk,
    input  wire                    rst_n,
    input  wire                    in_valid,
    input  wire signed [ACC_W-1:0] acc_in,
    input  wire signed [31:0]      mult_in,
    input  wire        [4:0]       rshift_in,
    input  wire signed [7:0]       zp_out,
    input  wire signed [7:0]       qmin,
    input  wire signed [7:0]       qmax,
    output wire                    out_valid,
    output wire signed [7:0]       y_out
);

    localparam REQ_LAT = 8;   // clock dari in_valid ke out_valid

    // synthesis translate_off
    initial begin
        if (ACC_W > 32) begin
            $display("pw_requant: ERROR ACC_W harus <= 32 (nilai: %0d)", ACC_W);
            $finish;
        end
    end
    // synthesis translate_on

    // sign-extend ke 32 bit (kedua sisi bertanda)
    wire signed [31:0] acc_ext = acc_in;

    // ---- S1: register masukan --------------------------------------------------
    reg                v1;
    reg signed [31:0]  acc1;
    reg signed [31:0]  mult1;
    reg        [4:0]   rs1;

    // ---- S2: perkalian 32 x 32 -> 64 bit bertanda -------------------------------
    reg                v2;
    reg signed [63:0]  prod2;
    reg        [4:0]   rs2;

    // ---- S3: register hasil kali (memudahkan Vivado memakai register DSP) -------
    reg                v3;
    reg signed [63:0]  prod3;
    reg        [4:0]   rs3;

    // ---- S4: tambah nudge -------------------------------------------------------
    reg                v4;
    reg signed [63:0]  num4;
    reg        [4:0]   rs4;
    wire signed [63:0] nudge3 = prod3[63] ? -64'sd1073741823 : 64'sd1073741824;

    // ---- S5: bagi 2^31 dibulatkan ke nol ---------------------------------------
    reg                v5;
    reg signed [31:0]  hi5;
    reg        [4:0]   rs5;
    wire signed [63:0] adj4 = num4 + (num4[63] ? 64'sd2147483647 : 64'sd0);

    // ---- S6: geser aritmetika, sisa, dan ambang pembulatan ----------------------
    reg                v6;
    reg signed [31:0]  sh6;
    reg        [31:0]  rem6;
    reg        [31:0]  thr6;
    wire       [31:0]  mask5 = (32'd1 << rs5) - 32'd1;

    // ---- S7: pembulatan ke terdekat --------------------------------------------
    reg                v7;
    reg signed [31:0]  rq7;

    // ---- S8: tambah zero-point output dan clamp ---------------------------------
    reg                v8;
    reg signed [7:0]   y8;
    wire signed [32:0] tmp7  = $signed({rq7[31], rq7}) + $signed({{25{zp_out[7]}}, zp_out});
    wire signed [32:0] qmin_e = $signed({{25{qmin[7]}}, qmin});
    wire signed [32:0] qmax_e = $signed({{25{qmax[7]}}, qmax});

    // bit valid: reset sinkron aktif-rendah
    always @(posedge clk) begin
        if (!rst_n) begin
            v1 <= 1'b0; v2 <= 1'b0; v3 <= 1'b0; v4 <= 1'b0;
            v5 <= 1'b0; v6 <= 1'b0; v7 <= 1'b0; v8 <= 1'b0;
        end else begin
            v1 <= in_valid;
            v2 <= v1;
            v3 <= v2;
            v4 <= v3;
            v5 <= v4;
            v6 <= v5;
            v7 <= v6;
            v8 <= v7;
        end
    end

    // jalur data (tanpa reset)
    always @(posedge clk) begin
        // S1
        acc1  <= acc_ext;
        mult1 <= mult_in;
        rs1   <= rshift_in;
        // S2
        prod2 <= acc1 * mult1;
        rs2   <= rs1;
        // S3
        prod3 <= prod2;
        rs3   <= rs2;
        // S4
        num4  <= prod3 + nudge3;
        rs4   <= rs3;
        // S5
        hi5   <= adj4 >>> 31;
        rs5   <= rs4;
        // S6
        sh6   <= hi5 >>> rs5;
        rem6  <= hi5 & mask5;
        thr6  <= (mask5 >> 1) + {31'd0, hi5[31]};
        // S7
        rq7   <= sh6 + ((rem6 > thr6) ? 32'sd1 : 32'sd0);
        // S8
        y8    <= (tmp7 < qmin_e) ? qmin :
                 (tmp7 > qmax_e) ? qmax : tmp7[7:0];
    end

    assign out_valid = v8;
    assign y_out     = y8;

endmodule
