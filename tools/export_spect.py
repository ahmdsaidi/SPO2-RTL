import os
os.environ["TF_CPP_MIN_LOG_LEVEL"] = "2"
import tensorflow as tf
import tflite

MODEL = "models/01_final_spo2_model_hybrid_cnn_int8.tflite"
OUT = "reports/model_spec.md"
PAD = {0: "SAME", 1: "VALID"}
ACT = {0: "NONE", 1: "RELU", 2: "RELU_N1_1", 3: "RELU6", 4: "TANH"}

itp = tf.lite.Interpreter(
    model_path=MODEL,
    experimental_op_resolver_type=
        tf.lite.experimental.OpResolverType.BUILTIN_WITHOUT_DEFAULT_DELEGATES)
itp.allocate_tensors()
T = {t["index"]: t for t in itp.get_tensor_details()}
ops = itp._get_ops_details()

model = tflite.Model.GetRootAsModel(open(MODEL, "rb").read(), 0)
sg = model.Subgraphs(0)
assert sg.OperatorsLength() == len(ops), "jumlah op tidak sama"

def q(t):
    p = t["quantization_parameters"]
    s, z = p["scales"], p["zero_points"]
    if len(s) == 0:
        return "-"
    if len(s) == 1:
        return f"s={s[0]:.6g}, zp={int(z[0])}"
    return f"per-ch[{len(s)}] s={s.min():.3g}..{s.max():.3g}, zp={int(z[0])}"

def options(op_fb, name):
    t = op_fb.BuiltinOptions()
    if t is None:
        return {}
    try:
        if name in ("CONV_2D", "DEPTHWISE_CONV_2D"):
            o = (tflite.Conv2DOptions() if name == "CONV_2D"
                 else tflite.DepthwiseConv2DOptions())
            o.Init(t.Bytes, t.Pos)
            return dict(stride=f"{o.StrideH()}x{o.StrideW()}",
                        pad=PAD.get(o.Padding()),
                        act=ACT.get(o.FusedActivationFunction()))
        if name == "MAX_POOL_2D":
            o = tflite.Pool2DOptions(); o.Init(t.Bytes, t.Pos)
            return dict(stride=f"{o.StrideH()}x{o.StrideW()}",
                        pad=PAD.get(o.Padding()),
                        act=ACT.get(o.FusedActivationFunction()),
                        window=f"{o.FilterHeight()}x{o.FilterWidth()}")
        if name == "FULLY_CONNECTED":
            o = tflite.FullyConnectedOptions(); o.Init(t.Bytes, t.Pos)
            return dict(act=ACT.get(o.FusedActivationFunction()))
        if name in ("MUL", "ADD"):
            o = (tflite.MulOptions() if name == "MUL" else tflite.AddOptions())
            o.Init(t.Bytes, t.Pos)
            return dict(act=ACT.get(o.FusedActivationFunction()))
    except Exception as e:
        return dict(err=str(e))
    return {}

SKIP = {"EXPAND_DIMS", "RESHAPE"}
L = ["# Spesifikasi model (diekstrak otomatis)\n",
     "EXPAND_DIMS dan RESHAPE dilewati (hanya mengubah bentuk data).\n",
     "## Graf\n",
     "| idx | op | in | out | stride | pad | act | window | out quant |",
     "|---|---|---|---|---|---|---|---|---|"]
W = ["\n## Bobot\n",
     "| idx | op | shape bobot | quant bobot | quant input | tipe bias |",
     "|---|---|---|---|---|---|"]

for i, op in enumerate(ops):
    name = op["op_name"]
    if name in SKIP:
        continue
    ins = [T[int(j)] for j in op["inputs"] if int(j) >= 0]
    outs = [T[int(j)] for j in op["outputs"]]
    o = options(sg.Operators(i), name)
    L.append(f"| {op['index']} | {name} | {list(map(int, ins[0]['shape']))} | "
             f"{list(map(int, outs[0]['shape']))} | {o.get('stride','')} | "
             f"{o.get('pad','')} | {o.get('act','')} | {o.get('window','')} | "
             f"{q(outs[0])} |")
    if name in ("CONV_2D", "DEPTHWISE_CONV_2D", "FULLY_CONNECTED") and len(ins) > 1:
        bias = ins[2]["dtype"].__name__ if len(ins) > 2 else "-"
        W.append(f"| {op['index']} | {name} | {list(map(int, ins[1]['shape']))} | "
                 f"{q(ins[1])} | {q(ins[0])} | {bias} |")

with open(OUT, "w", encoding="utf-8") as f:
    f.write("\n".join(L + W) + "\n")
print("Selesai ->", OUT)