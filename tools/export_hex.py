r"""Ubah vektor uji golden (.npz) menjadi file hex untuk $readmemh Verilog.

Pemakaian (dari folder spo2-rtl, venv .venv aktif):
    python tools\export_hex.py 7        # atau 16, 25

Masukan : reports/golden_pw_op<N>.npz   (dibuat oleh golden_pw.py)
Keluaran: reports/hex/pw_op<N>/
    x.hex         input, int8, 2 digit hex, alamat = t*CIN + ci
    w.hex         bobot, int8, 2 digit hex, alamat = co*CIN + ci
    bias.hex      bias terlipat, int32, 8 digit hex, alamat = co
    mult.hex      pengali requant Q31, int32, 8 digit hex, alamat = co
    rshift.hex    geser kanan requant (positif), 2 digit hex, alamat = co
    expected.hex  keluaran yang benar, int8, 2 digit hex, alamat = t*COUT + co
    params.vh     konstanta ukuran untuk di-include di Verilog
Satu nilai per baris. Nilai negatif ditulis dalam bentuk two's complement.
"""
import math
import os
import sys

import numpy as np


def hexlines(arr, bits):
    """Array integer -> daftar string hex two's complement selebar `bits`."""
    mask = (1 << bits) - 1
    digits = bits // 4
    return [f"{int(v) & mask:0{digits}X}" for v in np.asarray(arr).ravel()]


def write_lines(path, lines):
    with open(path, "w", newline="\n") as f:
        f.write("\n".join(lines) + "\n")


def bits_signed(v):
    """Jumlah bit bertanda minimum untuk menampung magnitudo v."""
    return int(math.ceil(math.log2(int(v) + 1))) + 1


def main():
    idx = int(sys.argv[1]) if len(sys.argv) > 1 else 7
    src = f"reports/golden_pw_op{idx}.npz"
    if not os.path.exists(src):
        sys.exit(f"{src} tidak ada. Jalankan dulu: python tools\\golden_pw.py {idx}")
    d = np.load(src)

    x, w, expected = d["x"], d["w"], d["expected"]
    bias, mult, shift = d["bias_folded"], d["mult"], d["shift"]
    zp_out, qmin, qmax = int(d["zp_out"]), int(d["qmin"]), int(d["qmax"])

    L, cin = x.shape
    cout = w.shape[0]
    assert w.shape[1] == cin, "ukuran bobot tidak cocok dengan input"
    assert expected.shape == (L, cout), "ukuran keluaran tidak cocok"
    assert bias.min() >= -(1 << 31) and bias.max() < (1 << 31), \
        "bias terlipat tidak muat di 32 bit"
    assert mult.min() >= 0 and mult.max() < (1 << 31), "pengali di luar int32 positif"
    assert shift.max() <= 0, "ada geser kiri; format ini belum mendukungnya"
    rshift = -shift

    out = f"reports/hex/pw_op{idx}"
    os.makedirs(out, exist_ok=True)
    write_lines(f"{out}/x.hex", hexlines(x, 8))
    write_lines(f"{out}/w.hex", hexlines(w, 8))
    write_lines(f"{out}/bias.hex", hexlines(bias, 32))
    write_lines(f"{out}/mult.hex", hexlines(mult, 32))
    write_lines(f"{out}/rshift.hex", hexlines(rshift, 8))
    write_lines(f"{out}/expected.hex", hexlines(expected, 8))

    write_lines(f"{out}/params.vh", [
        f"// Dibuat otomatis dari golden_pw_op{idx}.npz - jangan diedit manual",
        "// Layout memori (row-major):",
        "//   x        [t*PW_CIN  + ci]   int8",
        "//   w        [co*PW_CIN + ci]   int8",
        "//   bias     [co]               int32 (zero-point input sudah terlipat)",
        "//   mult     [co]               int32 positif, format Q31",
        "//   rshift   [co]               geser kanan setelah perkalian Q31",
        "//   expected [t*PW_COUT + co]   int8",
        f"localparam integer PW_L      = {L};",
        f"localparam integer PW_CIN    = {cin};",
        f"localparam integer PW_COUT   = {cout};",
        f"localparam integer PW_ZP_OUT = {zp_out};",
        f"localparam integer PW_QMIN   = {qmin};",
        f"localparam integer PW_QMAX   = {qmax};",
    ])

    # Info untuk menentukan lebar akumulator
    worst_prod = cin * 128 * 127
    worst = worst_prod + int(np.abs(bias).max())
    print(f"Layer op {idx}: L={L}, Cin={cin}, Cout={cout}")
    print(f"bias terlipat: {int(bias.min())} .. {int(bias.max())} "
          f"(~{bits_signed(np.abs(bias).max())} bit)")
    print(f"batas terburuk akumulator: {worst} (~{bits_signed(worst)} bit bertanda)")
    print(f"rshift: {int(rshift.min())} .. {int(rshift.max())}")
    print(f"File ditulis ke {out}/")


if __name__ == "__main__":
    main()
