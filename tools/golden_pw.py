"""Golden model integer untuk satu layer CONV_2D 1x1 (pointwise) model SpO2 INT8.

Tujuan: membuktikan bahwa perhitungan integer murni (yang nanti ditiru RTL)
menghasilkan keluaran yang sama persis (bit per bit) dengan TFLite.

Script membandingkan dengan DUA jenis kernel TFLite:
  - REFERENSI : implementasi acuan (sama semantiknya dengan CMSIS-NN / Ethos-U)
  - OPTIMASI  : kernel cepat bawaan CPU PC (bisa punya pembulatan sedikit beda)

Cara pakai (dari folder spo2-rtl, venv .venv aktif):
    python tools\\golden_pw.py 7      # PW1; juga bisa 16 (PW2) atau 25 (PW3)
"""
import math
import sys

import numpy as np

MODEL = "models/01_final_spo2_model_hybrid_cnn_int8.tflite"
INT32_MIN = -(1 << 31)
INT32_MAX = (1 << 31) - 1


# --------------------------------------------------------------------------
# Aritmetika requantization (meniru kernel referensi TFLite)
# --------------------------------------------------------------------------
def quantize_multiplier(m):
    """Bilangan real m -> (pengali int32 format Q31, shift)."""
    if m == 0.0:
        return 0, 0
    q, shift = math.frexp(m)                      # m = q * 2**shift, 0.5 <= q < 1
    q_fixed = int(math.floor(q * (1 << 31) + 0.5))
    if q_fixed == (1 << 31):
        q_fixed //= 2
        shift += 1
    if shift < -31:
        return 0, 0
    return q_fixed, shift


def srdhm(a, b):
    """SaturatingRoundingDoublingHighMul: (a * b * 2) >> 32 dengan pembulatan."""
    a = np.asarray(a, dtype=np.int64)
    b = np.asarray(b, dtype=np.int64)
    ab = a * b
    nudge = np.where(ab >= 0, 1 << 30, 1 - (1 << 30))
    num = ab + nudge
    res = np.where(num >= 0, num >> 31, -((-num) >> 31))   # bagi, bulat ke nol
    return np.where((a == INT32_MIN) & (b == INT32_MIN), INT32_MAX, res)


def rdbpot(x, e):
    """RoundingDivideByPOT: x / 2**e dengan pembulatan ke terdekat."""
    x = np.asarray(x, dtype=np.int64)
    e = np.asarray(e, dtype=np.int64)
    mask = np.left_shift(np.int64(1), e) - 1
    rem = x & mask
    thr = (mask >> 1) + (x < 0).astype(np.int64)
    return (x >> e) + (rem > thr).astype(np.int64)


def requant(acc, mult, shift, zp_out, qmin, qmax):
    """acc int32 -> int8: kalikan pengali per channel, geser, tambah zp, clamp."""
    left = np.maximum(shift, 0)
    right = np.maximum(-shift, 0)
    a = np.asarray(acc, dtype=np.int64) * np.left_shift(np.int64(1), left)
    v = rdbpot(srdhm(a, mult), right) + zp_out
    return np.clip(v, qmin, qmax).astype(np.int8)


# --------------------------------------------------------------------------
def run(tf, idx, resolver, label, info=False, save=False):
    itp = tf.lite.Interpreter(
        model_path=MODEL,
        experimental_op_resolver_type=resolver,
        experimental_preserve_all_tensors=True)
    itp.allocate_tensors()
    T = {t["index"]: t for t in itp.get_tensor_details()}

    op = next(o for o in itp._get_ops_details() if o["index"] == idx)
    if op["op_name"] != "CONV_2D":
        sys.exit(f"Op {idx} adalah {op['op_name']}, bukan CONV_2D")
    i_x, i_w, i_b = (int(j) for j in op["inputs"][:3])
    i_y = int(op["outputs"][0])

    W4 = itp.get_tensor(i_w)
    if W4.shape[1] != 1 or W4.shape[2] != 1:
        sys.exit("Script ini hanya untuk conv 1x1 (pointwise)")
    cout, cin = int(W4.shape[0]), int(W4.shape[3])
    W = W4.reshape(cout, cin).astype(np.int64)
    bias = itp.get_tensor(i_b).astype(np.int64)

    qx = T[i_x]["quantization_parameters"]
    qw = T[i_w]["quantization_parameters"]
    qy = T[i_y]["quantization_parameters"]
    s_in, zp_in = float(qx["scales"][0]), int(qx["zero_points"][0])
    s_out, zp_out = float(qy["scales"][0]), int(qy["zero_points"][0])
    s_w = [float(s) for s in qw["scales"]]

    mq = [quantize_multiplier(s_in * s / s_out) for s in s_w]
    mult = np.array([m for m, _ in mq], dtype=np.int64)
    shift = np.array([s for _, s in mq], dtype=np.int64)
    qmin, qmax = max(-128, zp_out), 127        # ReLU menyatu: batas bawah = zp keluaran
    bias_f = bias - zp_in * W.sum(axis=1)      # zero-point input dilipat ke bias

    if info:
        print(f"Layer op {idx}: Cin={cin}, Cout={cout}")
        print(f"zp_in={zp_in}, zp_out={zp_out}, clamp=[{qmin}, {qmax}]")
        print(f"pengali Q31: {mult.min()} .. {mult.max()}, "
              f"shift: {shift.min()} .. {shift.max()}")

    def feed(trial):
        rng = np.random.default_rng(trial)
        for d in itp.get_input_details():
            shp = d["shape"]
            if trial == 4 and "cnn" in d["name"]:
                t = np.arange(int(shp[1]))
                sig = 60 * np.sin(2 * np.pi * t / 100) + rng.normal(0, 5, len(t))
                arr = np.clip(np.round(sig), -128, 127).astype(np.int8).reshape(shp)
            else:
                arr = rng.integers(-128, 128, size=shp, dtype=np.int8)
            itp.set_tensor(d["index"], arr)

    print(f"\n=== Kernel TFLite: {label} ===")
    total_bad, total_n, diffs = 0, 0, {}
    for trial in range(5):
        feed(trial)
        itp.invoke()
        X = itp.get_tensor(i_x).reshape(-1, cin).astype(np.int64)
        Y = itp.get_tensor(i_y).reshape(-1, cout)

        acc = (X - zp_in) @ W.T + bias         # versi asli
        acc_f = X @ W.T + bias_f               # versi bias terlipat (untuk RTL)
        same_fold = bool(np.array_equal(acc, acc_f))
        ref = requant(acc_f, mult, shift, zp_out, qmin, qmax)

        d = ref.astype(np.int64) - Y.astype(np.int64)
        bad = int((d != 0).sum())
        for v in d[d != 0].ravel():
            diffs[int(v)] = diffs.get(int(v), 0) + 1
        total_bad += bad
        total_n += Y.size
        peak = int(np.abs(acc_f).max())
        bits = int(math.ceil(math.log2(peak + 1))) + 1
        print(f"trial {trial}: mismatch {bad}/{Y.size}, lipat bias identik={same_fold}, "
              f"acc [{int(acc_f.min())}, {int(acc_f.max())}] (~{bits} bit)")

    print(f"TOTAL mismatch: {total_bad} dari {total_n}; "
          f"selisih (golden - TFLite): {diffs if diffs else 'tidak ada'}")

    if save:
        out = f"reports/golden_pw_op{idx}.npz"
        np.savez(out, x=X.astype(np.int8), w=W.astype(np.int8), bias_folded=bias_f,
                 mult=mult, shift=shift, zp_out=zp_out, qmin=qmin, qmax=qmax,
                 expected=Y)
        print("Vektor uji (trial terakhir, kernel ini) disimpan ->", out)
    return total_bad


def main():
    import os
    os.environ["TF_CPP_MIN_LOG_LEVEL"] = "2"
    import tensorflow as tf

    idx = int(sys.argv[1]) if len(sys.argv) > 1 else 7
    R = tf.lite.experimental.OpResolverType

    bad_ref = run(tf, idx, R.BUILTIN_REF, "REFERENSI (BUILTIN_REF)",
                  info=True, save=True)
    bad_opt = run(tf, idx, R.BUILTIN_WITHOUT_DEFAULT_DELEGATES,
                  "OPTIMASI (kernel cepat CPU PC)")

    print("\n================ RINGKASAN ================")
    print(f"Golden vs kernel REFERENSI : {bad_ref} selisih")
    print(f"Golden vs kernel OPTIMASI  : {bad_opt} selisih")
    if bad_ref == 0 and bad_opt == 0:
        print("-> COCOK PERSIS di keduanya.")
    elif bad_ref == 0:
        print("-> Golden COCOK dengan referensi; kernel optimasi PC yang berbeda pembulatan.")
    else:
        print("-> Ada selisih juga terhadap referensi: golden model perlu diperiksa.")


if __name__ == "__main__":
    main()