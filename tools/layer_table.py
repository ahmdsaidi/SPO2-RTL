import os
os.environ["TF_CPP_MIN_LOG_LEVEL"] = "2"
import numpy as np
import pandas as pd
import tensorflow as tf

MODEL = "models/01_final_spo2_model_hybrid_cnn_int8.tflite"
itp = tf.lite.Interpreter(
    model_path=MODEL,
    experimental_op_resolver_type=
        tf.lite.experimental.OpResolverType.BUILTIN_WITHOUT_DEFAULT_DELEGATES)
itp.allocate_tensors()

T = {t["index"]: t for t in itp.get_tensor_details()}
rows = []
for op in itp._get_ops_details():
    name = op["op_name"]
    ins = [T[i] for i in op["inputs"] if i >= 0]
    outs = [T[i] for i in op["outputs"]]
    out_shape = tuple(int(x) for x in outs[0]["shape"])
    in_shape = tuple(int(x) for x in ins[0]["shape"])
    macs = 0
    if name == "CONV_2D":
        k = ins[1]["shape"]                      # [Cout, kh, kw, Cin]
        macs = int(np.prod(out_shape)) * int(k[1]) * int(k[2]) * int(k[3])
    elif name == "DEPTHWISE_CONV_2D":
        k = ins[1]["shape"]                      # [1, kh, kw, Cout]
        macs = int(np.prod(out_shape)) * int(k[1]) * int(k[2])
    elif name == "FULLY_CONNECTED":
        k = ins[1]["shape"]                      # [out, in]
        macs = int(np.prod(out_shape[:-1])) * int(k[0]) * int(k[1])
    rows.append(dict(idx=op["index"], op=name, input=in_shape,
                     output=out_shape, macs=macs))

df = pd.DataFrame(rows)
df["pct"] = (100 * df["macs"] / df["macs"].sum()).round(1)
pd.set_option("display.width", 200)
print(df.to_string(index=False))
print("\nTotal MAC (hitungan sendiri):", df["macs"].sum())
print("Total MAC (CSV Vela):        2508408")
df.to_csv("reports/layer_table.csv", index=False)

print("\n=== INPUT CONCATENATION ===")
for op in itp._get_ops_details():
    if op["op_name"] == "CONCATENATION":
        for i in op["inputs"]:
            t = T[int(i)]
            print(t["name"], list(t["shape"]), t["quantization"])