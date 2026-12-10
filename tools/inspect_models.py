import os, glob
os.environ["TF_CPP_MIN_LOG_LEVEL"] = "2"   # sembunyikan pesan TF yang berisik
from collections import Counter
import pandas as pd
import tensorflow as tf

MODEL = "models/01_final_spo2_model_hybrid_cnn_int8.tflite"

# ---------- Bagian 1: CSV Vela ----------
csvs = glob.glob("reports/*.csv")
print("CSV ditemukan:", csvs)
df = pd.read_csv(csvs[0])
cols = ["accelerator_configuration", "core_clock", "nn_macs", "cycles_npu",
        "cycles_total", "sram_memory_used", "total_original_weights",
        "inference_time"]
print("\n=== CSV VELA ===")
print(df[[c for c in cols if c in df.columns]].to_string())

# ---------- Bagian 2: isi model .tflite ----------
itp = tf.lite.Interpreter(model_path=MODEL)
itp.allocate_tensors()

print("\n=== INPUT ===")
for d in itp.get_input_details():
    print(d["name"], d["shape"], d["dtype"].__name__, d["quantization"])

print("\n=== OUTPUT ===")
for d in itp.get_output_details():
    print(d["name"], d["shape"], d["dtype"].__name__, d["quantization"])

ops = itp._get_ops_details()
print("\n=== DAFTAR OPERATOR (berurutan) ===")
for op in ops:
    print(op["index"], op["op_name"])

print("\n=== RINGKASAN JENIS OPERATOR ===")
for name, n in Counter(op["op_name"] for op in ops).most_common():
    print(f"{name}: {n}")