# Panduan Tim & Konteks Lengkap Akselerator RTL SpO2 (Target: Vivado / Kria KV260)

> **Dokumen ini bersifat mandiri (*self-contained*).**  
> Dibuat untuk dibagikan ke **3 anggota tim** dan dipakai langsung sebagai **konteks utama untuk AI agent (Antigravity)** di komputer masing-masing agar tim dapat bekerja **secara paralel** mengikuti alur kerja 11 langkah hingga lulus simulasi di Vivado.

---

## 0. Instruksi untuk Antigravity (AI Agent) di Komputer Lain

Jika pengguna meminta bantuan mengerjakan proyek ini, ikuti aturan berikut:

1. **Baca dokumen ini terlebih dahulu secara utuh.** Jika tersedia di repo, dokumen rujukan utama lainnya adalah:
   - [laporan_analisis_akselerator_spo2.md](laporan_analisis_akselerator_spo2.md) (laporan analisis lengkap & keputusan K1–K20)
   - [model_spec.md](reports/model_spec.md) & [layer_table.csv](reports/layer_table.csv)
   - [golden_pw.py](tools/golden_pw.py) & [export_hex.py](tools/export_hex.py)
   - Vektor uji siap pakai di `reports/hex/pw_op7/`, `reports/hex/pw_op16/`, `reports/hex/pw_op25/`
2. **Urutan sumber kebenaran** (bila ada perbedaan angka):
   1. `models/01_final_spo2_model_hybrid_cnn_int8.tflite` dan **kernel referensi TFLite (`BUILTIN_REF`)**.
   2. `tools/golden_pw.py` dan file `.npz` / `.hex` turunannya.
   3. `reports/model_spec.md` dan `reports/layer_table.csv`.
   4. `laporan_analisis_akselerator_spo2.md` dan dokumen ini.
3. **Aturan keras RTL & verifikasi:**
   - **Toleransi nol:** keluaran simulasi RTL **harus identik bit per bit** dengan `expected.hex` (`0 selisih`).
   - **Jangan mengubah kuantisasi, skala, *zero-point*, atau melipat *BatchNorm* (`MUL`/`ADD`)** ke layer lain.
   - **Acuan adalah kernel referensi TFLite**, bukan kernel optimasi CPU PC (kernel PC berbeda `+1` pada 0,1%–0,4% nilai).
   - **Bedakan tingkat kepastian:** sebutkan dengan jujur mana yang *terverifikasi*, *estimasi*, atau *asumsi/draf*.
   - **Jangan mengubah kontrak port antar modul secara sepihak.** Bila ada sinyal yang bertanda **Draf**, konfirmasikan dulu dengan pengguna sebelum menulis RTL lintas modul.
   - **Jangan pernah menyentuh/mengubah repo Grove** jika ada di mesin pengguna.
   - **Wajib push ke repo `SPO2-RTL`:** setiap penambahan file baru maupun perubahan file proyek (dokumen, blok diagram, RTL `.v`, *testbench*, script) **harus di-commit dan di-push ke `https://github.com/ahmdsaidi/SPO2-RTL.git`** (lihat aturan lengkap di Bagian 7.1). Jangan pernah *commit* file hasil *build*/simulasi Vivado, `.venv/`, atau data mentah MIMIC-III.
   - **Bahasa komunikasi:** Bahasa Indonesia sederhana dan jelas (anggota tim masih baru di *machine learning*, jelaskan istilah teknis secara ringkas saat muncul).
4. **Cek peran pengguna:** tanyakan (jika belum disebut) pengguna ini adalah **Orang 1**, **Orang 2**, atau **Orang 3**, dan sedang berada di **Langkah keberapa (1–11)** pada Bagian 9.

---

## 1. Ringkasan Proyek & Status Keputusan

| Aspek | Ketentuan | Status |
|---|---|---|
| **Tujuan** | Membuat IP akselerator RTL (Verilog) untuk mempercepat bagian terberat model estimasi **SpO2** dari sinyal PPG | Terkonfirmasi |
| **Model acuan** | `models/01_final_spo2_model_hybrid_cnn_int8.tflite` *(tanpa `_vela` agar graf per layer utuh)* | Terkonfirmasi |
| **Bagian masuk RTL (HW)** | **3 layer *Pointwise Convolution 1×1* (`idx 7`, `idx 16`, `idx 25`)** — memakan **91,4% MAC** (`2.236.928` dari `2.448.368` MAC) | Terkonfirmasi tim |
| **Bagian tetap di Software (SW)** | Seluruh layer lainnya (`idx 1–3, 6, 10–12, 15, 19–21, 24, 27–36`) dan ekstraksi 9 fitur tabular | Terkonfirmasi tim |
| **Bentuk IP RTL** | **1 blok akselerator parametrik** yang melayani ketiga layer (`idx 7, 16, 25`) via konfigurasi `Cin`, `Cout`, `L`, serta parameter paralelisme `P` (mulai `P = 1`) | Draf arsitektur |
| **Tool simulasi & sintesis** | **AMD Vivado** | Terkonfirmasi |
| **Target FPGA** | **Kria KV260** (`Zynq UltraScale+ XCK26`, part: `xck26-sfvc784-2LV-c`) | Terkonfirmasi |
| **CPU Host** | *Lihat catatan penting di Bagian 1.1 mengenai KV260 vs Cortex-M33* | Perlu klarifikasi mentor |
| **Jumlah anggota tim** | **3 orang** (bekerja paralel) | Terkonfirmasi |
| **Target akhir saat ini** | **Lulus simulasi di Vivado** (`0 selisih` terhadap `expected.hex` pada `pw_op7`, `pw_op16`, dan `pw_op25`), plus laporan sintesis bila sempat | Terkonfirmasi |

### 1.1 Catatan Penting: "Kria KV260" vs "Cortex-M33"

> [!WARNING]
> **Perlu dikonfirmasi ke mentor sebelum tahap integrasi bus CPU (di luar simulasi Vivado inti):**
> - Chip pada board **Kria KV260 (`Zynq UltraScale+ XCK26`)** memiliki prosesor bawaan (**PS / Processing System**) berupa **ARM Cortex-A53** (quad-core) dan **ARM Cortex-R5F** (dual-core), **bukan Cortex-M33**.
> - **Cortex-M33** umumnya adalah prosesor pada board mikrokontroler terpisah (misalnya keluarga Cortex-M / board pembanding yang dipasangkan dengan Arm Ethos-U55) **atau** dijalankan sebagai *soft-core* terpisah di dalam logika FPGA.
> - **Dampak pada kerja tim saat ini:** **TIDAK menghalangi simulasi Vivado!** Karena target sekarang adalah blok akselerator RTL mandiri yang diuji lewat *testbench* di Vivado, desain inti tetap bisa langsung dikerjakan. Setelah inti lulus simulasi, konfirmasikan ke mentor apakah CPU host akhirnya **PS Cortex-A53 (AXI-Lite/AXI)** atau **Cortex-M33 (AHB/APB atau *soft-core*)**.

---

## 2. Dasar Pengetahuan Model (Wajib Dipahami Tim, Tanpa Teori Training ML)

### 2.1 Apa yang Dilakukan Model Ini?
Model ini menerima **2 input**, lalu mengeluarkan **2 output**:
- **Input 1 (Sinyal PPG):** `[1, 1250, 1]` `int8` (`scale = 0,0436252`, `zp = 7`) — 1 garis gelombang sensor sepanjang `1250` titik waktu (kemungkinan 10 detik @ 125 Hz, belum dikonfirmasi dari notebook).
- **Input 2 (Fitur Tabular):** `[1, 9]` `int8` (`scale = 0,0873432`, `zp = -98`) — 9 angka ringkasan bentuk gelombang.
- **Output 1 (Klasifikasi Triage):** `[1, 4]` `int8` (`scale = 0,00390625`, `zp = -128`) — peluang 4 kelas kondisi (jumlah = 100%, hasil `SOFTMAX`).
- **Output 2 (Regresi SpO2):** `[1, 1]` `int8` (`scale = 0,390976`, `zp = -128`) — 1 angka prediksi nilai SpO2 *(tanpa aktivasi / `NONE`)*.

### 2.2 Bagaimana Sinyal 1D Terkait dengan Video/Gambar 2D?
Banyak tutorial YouTube (misalnya soal Pointwise 1×1) menjelaskan konvolusi memakai **gambar 2D** (`Tinggi × Lebar × Channel`). Hubungannya dengan proyek kita sangat langsung:
- **Gambar 2D:** kotak `H × W` piksel, dengan ketebalan `C` lapis (*channel*).
- **Sinyal 1D SpO2:** sama persis dengan **gambar setinggi 1 piksel saja (`H = 1`, `W = L` titik waktu, tebal `C` garis sinyal)**!
- Oleh karena itu TensorFlow Lite menyimpan bentuk data sebagai **`(1, 1, L, C)`** dan tetap menyebut operatornya `CONV_2D` kernel `1×1`.
- **Dari mana datangnya 16, 32, 64, 128 channel jika sensor hanya 1 garis?**  
  Pada `idx 1` (`CONV_2D` awal), 1 garis sinyal asli disaring menggunakan 16 filter pola berbeda sehingga lahir **16 garis sinyal paralel**. Di tahap selanjutnya, jumlah garis terus ditambah untuk menangkap kombinasi pola yang lebih kaya (`16 → 32 → 64 → 128`), sementara panjang waktu `L` diperkecil separuh oleh `MAX_POOL_2D` agar informasi makin ringkas dan ukuran memori aktivasi tetap konstan (**~10 KB** per buffer!).

### 2.3 Cara Melihat Model di Netron
- **Cara tercepat:** buka **https://netron.app** lalu seret `models/01_final_spo2_model_hybrid_cnn_int8.tflite` ke browser (berjalan lokal, file tidak diunggah).
- **Via Python:** `pip install netron` lalu jalankan `netron models/01_final_spo2_model_hybrid_cnn_int8.tflite -b`.
- **Yang bisa dilihat di Netron:** alur graf, bentuk tensor, *stride/padding*, aktivasi (`RELU`), parameter kuantisasi (`scale`, `zero_point`), dan nilai mentah bobot/bias.
- **Keterbatasan Netron:** Netron **tidak** menampilkan pemakaian sumber daya hardware (SRAM, BRAM, LUT, FF, DSP, atau *clock cycle*).

### 2.4 Peta Lengkap Seluruh Operasi (`idx 0` – `idx 36`)

Alur global model:

```mermaid
flowchart TD
    IN1["Input Sinyal PPG (1, 1250, 1)"] --> A["idx 0-4: Conv Awal k=7 s=2 + BN (625x16)"]
    A --> B["idx 5-13: Depthwise k=5 + PW1 16->32 + MaxPool + BN (312x32)"]
    B --> C["idx 14-22: Depthwise k=5 + PW2 32->64 + MaxPool + BN (156x64)"]
    C --> D["idx 23-26: Depthwise k=3 + PW3 64->128 (156x128)"]
    D --> E["idx 27: MEAN Global Avg Pool (128)"]

    IN2["Input Tabular (1, 9)"] --> F["idx 28-30: FC 9->16 + BN (16)"]

    E --> G["idx 31: CONCATENATION (128 + 16 = 144)"]
    F --> G
    G --> H["idx 32-33: FC 144->64 (ReLU) -> FC 64->32 (ReLU)"]
    H --> O1["idx 34-35: FC 32->4 -> SOFTMAX (4 Kelas)"]
    H --> O2["idx 36: FC 32->1 (Estimasi SpO2)"]
```

Tabel rincian per `idx` *(sumber: `reports/layer_table.csv` & `reports/model_spec.md`)*:

| idx | Operator | Input → Output | Keterangan & Efek ke `t`/`C` | MAC | % MAC | Partisi |
|---|---|---|---|---:|---:|---|
| 0 | `EXPAND_DIMS` | `(1,1250,1)` → `(1,1,1250,1)` | Pembungkus dimensi (1D → 2D setinggi 1) | 0 | 0,0% | Abaikan |
| 1 | `CONV_2D` | `(1,1,1250,1)` → `(1,1,625,16)` | Conv awal `k=7`, *stride* `1×2`, `SAME`, `RELU` (`t/2`, `C: 1→16`) | 70.000 | 2,9% | SW |
| 2 | `MUL` | `(1,1,625,16)` → `(1,1,625,16)` | BatchNorm tahap 1 (pengali skala); `t, C` tetap | 0 | 0,0% | SW |
| 3 | `ADD` | `(1,1,625,16)` → `(1,1,625,16)` | BatchNorm tahap 2 (geseran *offset*); `t, C` tetap | 0 | 0,0% | SW |
| 4 | `RESHAPE` | `(1,1,625,16)` → `(1,625,16)` | Hapus pembungkus dimensi | 0 | 0,0% | Abaikan |
| 5 | `EXPAND_DIMS` | `(1,625,16)` → `(1,1,625,16)` | Pembungkus dimensi | 0 | 0,0% | Abaikan |
| 6 | `DEPTHWISE_CONV_2D` | `(1,1,625,16)` → `(1,1,625,16)` | Jendela geser `k=5`, *stride* `1×1`, `SAME`, per-channel sendiri | 50.000 | 2,0% | SW |
| **7** | **`CONV_2D` (PW1)** | **`(1,1,625,16)` → `(1,1,625,32)`** | **Pointwise `1×1`, `VALID`, `RELU` (`t` tetap, `C: 16→32`)** | **320.000** | **13,1%** | **HW (RTL)** |
| 8–9 | `RESHAPE`/`EXPAND_DIMS` | `(1,1,625,32)` → `(1,1,625,32)` | Pembungkus dimensi | 0 | 0,0% | Abaikan |
| 10 | `MAX_POOL_2D` | `(1,1,625,32)` → `(1,1,312,32)` | Ambil maksimum tiap 2 titik (`1×2`, *stride* `1×2`) → **`t/2`** | 0 | 0,0% | SW |
| 11–12 | `MUL` + `ADD` | `(1,1,312,32)` → `(1,1,312,32)` | BatchNorm; `t, C` tetap | 0 | 0,0% | SW |
| 13–14 | `RESHAPE`/`EXPAND_DIMS` | `(1,1,312,32)` → `(1,1,312,32)` | Pembungkus dimensi | 0 | 0,0% | Abaikan |
| 15 | `DEPTHWISE_CONV_2D` | `(1,1,312,32)` → `(1,1,312,32)` | Jendela geser `k=5`, *stride* `1×1`, `SAME` | 49.920 | 2,0% | SW |
| **16** | **`CONV_2D` (PW2)** | **`(1,1,312,32)` → `(1,1,312,64)`** | **Pointwise `1×1`, `VALID`, `RELU` (`t` tetap, `C: 32→64`)** | **638.976** | **26,1%** | **HW (RTL)** |
| 17–18 | `RESHAPE`/`EXPAND_DIMS` | `(1,1,312,64)` → `(1,1,312,64)` | Pembungkus dimensi | 0 | 0,0% | Abaikan |
| 19 | `MAX_POOL_2D` | `(1,1,312,64)` → `(1,1,156,64)` | Ambil maksimum tiap 2 titik (`1×2`, *stride* `1×2`) → **`t/2`** | 0 | 0,0% | SW |
| 20–21 | `MUL` + `ADD` | `(1,1,156,64)` → `(1,1,156,64)` | BatchNorm; `t, C` tetap | 0 | 0,0% | SW |
| 22–23 | `RESHAPE`/`EXPAND_DIMS` | `(1,1,156,64)` → `(1,1,156,64)` | Pembungkus dimensi | 0 | 0,0% | Abaikan |
| 24 | `DEPTHWISE_CONV_2D` | `(1,1,156,64)` → `(1,1,156,64)` | Jendela geser `k=3`, *stride* `1×1`, `SAME` | 29.952 | 1,2% | SW |
| **25** | **`CONV_2D` (PW3)** | **`(1,1,156,64)` → `(1,1,156,128)`** | **Pointwise `1×1`, `VALID`, `RELU` (`t` tetap, `C: 64→128`)** | **1.277.952** | **52,2%** | **HW (RTL)** |
| 26 | `RESHAPE` | `(1,1,156,128)` → `(1,156,128)` | Hapus pembungkus dimensi | 0 | 0,0% | Abaikan |
| 27 | `MEAN` | `(1,156,128)` → `(1,128)` | *Global average pooling*: rata-rata seluruh `156` titik waktu | 0 | 0,0% | SW |
| 28 | `FULLY_CONNECTED` | `(1,9)` → `(1,16)` | Cabang tabular 9 fitur → 16 (`RELU`) | 144 | 0,0% | SW |
| 29–30 | `MUL` + `ADD` | `(1,16)` → `(1,16)` | BatchNorm cabang tabular | 0 | 0,0% | SW |
| 31 | `CONCATENATION` | `(1,128)` + `(1,16)` → `(1,144)` | Menggabung cabang sinyal & tabular (*scale*/*zp* sama) | 0 | 0,0% | SW |
| 32 | `FULLY_CONNECTED` | `(1,144)` → `(1,64)` | Layer gabungan 1 (`RELU`) | 9.216 | 0,4% | SW |
| 33 | `FULLY_CONNECTED` | `(1,64)` → `(1,32)` | Layer gabungan 2 (`RELU`) | 2.048 | 0,1% | SW |
| 34 | `FULLY_CONNECTED` | `(1,32)` → `(1,4)` | Skor mentah 4 kelas (`NONE`) | 128 | 0,0% | SW |
| 35 | `SOFTMAX` | `(1,4)` → `(1,4)` | Mengubah 4 skor menjadi probabilitas (jumlah = 100%) | 0 | 0,0% | SW |
| 36 | `FULLY_CONNECTED` | `(1,32)` → `(1,1)` | Output regresi SpO2 (`NONE`, dari `idx 33`) | 32 | 0,0% | SW |

**Ringkasan porsi beban MAC:**
- **Pointwise Conv (`idx 7, 16, 25`):** `2.236.928` MAC (**91,4%**) → **Target RTL Tim**
- Depthwise Conv (`idx 6, 15, 24`): `129.872` MAC (**5,3%**) → SW
- Conv awal (`idx 1`): `70.000` MAC (**2,9%**) → SW
- Fully Connected (`idx 28, 32–34, 36`): `11.568` MAC (**0,5%**) → SW
- **Total hitungan layer:** **`2.448.368` MAC** *(estimasi Vela `2.508.408`, selisih ~60 ribu kira-kira sebanding dengan elemen `MUL`+`ADD` namun belum terverifikasi)*.

### 2.5 Kenapa Sebelumnya `ReLU` Tapi di Ujung `Softmax`?
- **`ReLU`** (`max(0, x)`) dipakai di layer tengah karena berfungsi sebagai penyaring sinyal positif, murah di hardware, dan tidak membutuhkan keluaran berupa persentase. Di model `int8` ini, karena `zp_out = -128`, `ReLU` otomatis menyatu dengan *clamp* ke `[-128, 127]`.
- **`Softmax`** dipakai di `idx 35` karena tugas akhirnya adalah **memilih 1 dari 4 kelas** dengan keluaran berupa **peluang yang totalnya 100%**. Jika memakai `ReLU` dan keempat skor mentah bernilai negatif (misal `[-5, -2, -1, -8]`), `ReLU` akan memotong semuanya jadi `[0, 0, 0, 0]` sehingga informasi hilang. Di FPGA, `Softmax` mahal (eksponensial + pembagian) padahal hanya 4 angka, sehingga tepat dibiarkan di SW.

---

## 3. Gambaran Sumber Daya Hardware

### 3.1 Estimasi NPU Arm Vela *(bukan hasil ukur board fisik)*
Dari `reports/01_final_spo2_model_hybrid_cnn_int8_summary_Ethos_U55_High_End_Embedded.csv`:
- **Konfigurasi:** `Ethos_U55_128` @ 500 MHz
- **Total MAC:** `2.508.408` | **Cycle NPU:** `197.520` | **Cycle total:** `209.007`
- **Estimasi waktu inferensi:** `0,418 ms` (~`2.392` inferensi/detik)
- **Memori kerja (SRAM):** `42,17 KiB` | **Off-chip Flash:** `33,41 KiB` (bobot asli `42.832 B`, bobot terkompresi NPU `26.816 B`)
- **Pelajaran penting untuk FPGA:** rata-rata pemakaian hanya `~12,7 MAC/cycle` (~10% dari 128 MAC). Artinya model ini kecil—**array MAC raksasa tidak diperlukan**.

### 3.2 Perkiraan Kebutuhan FPGA Kria KV260 (`XCK26`) untuk Blok Pointwise v1
- **BRAM (on-chip):** butuh ~`39–40 KB` total buffer (`x` maks `10.000 B`, `y` maks `20.000 B`, `w` maks `8.192 B`, tabel `bias`+`mult`+`rshift` maks ~`1,15 KB`). Sangat kecil dibanding kapasitas KV260 (144 blok BRAM36K).
- **DSP slice:** ~`P` DSP untuk `P` jalur MAC `int8 × int8` + beberapa DSP untuk **1 unit *requantization*** bersama (`32-bit × 32-bit`).
- **Jumlah *clock cycle* (teori kasar, tanpa *overhead*):** `~ L × ceil(Cout / P) × Cin`.  
  Untuk `P = 1`: PW1 `320.000`, PW2 `638.976`, PW3 `1.277.952` (total **`2.236.928` cycle**). Untuk `P = 16`: ~`140.000` cycle.

---

## 4. Spesifikasi Teknis Pointwise Conv 1×1 & Data Uji Terverifikasi

### 4.1 Intuisi & Pseudocode
*Pointwise* berarti **per satu titik waktu `t`**: tidak melihat `t-1` atau `t+1`, tidak ada *padding*, *stride* `1×1`. Seluruh `Cin` channel di posisi `t` dicampur dengan bobot tiap channel output `co` menjadi `Cout` angka baru.

```text
Untuk setiap t (0 .. L-1):
  Untuk setiap co (0 .. Cout-1):
    acc = bias_f[co]                       // zero-point input sudah terlipat!
    Untuk setiap ci (0 .. Cin-1):
      acc = acc + ( x[t][ci] * w[co][ci] ) // x dan w bertanda int8 (-128..127)
    y[t][co] = clamp( requant(acc, mult[co], rshift[co]) + zp_out, qmin, qmax )
```

> **Trik bias terlipat (K11):**  
> Aslinya di TFLite input dikurangi `zp_in` terlebih dahulu (`(x - zp_in) * w`). Karena `-zp_in * sum(w[co])` konstan per `co`, nilai tersebut **sudah dihitung *offline*** dan digabung ke `bias.hex`. Di RTL, `x` dan `w` langsung dikalikan sebagai `signed [7:0]` apa adanya!

### 4.2 Rumus *Requantization* Bit-Exact (5 Langkah — Wajib Ditiru Persis)
Mengacu ke `golden_pw.py` dan Bagian 14.3 `laporan_analisis_akselerator_spo2.md`:

1. **Perkalian Q31 (64-bit bertanda):**  
   `prod = $signed(acc) * $signed(mult)`  
   *(Pada model ini `acc` disimpan `signed [31:0]`, `mult` selalu positif `2³⁰ ≤ mult < 2³¹`, disimpan `signed [31:0]`. Untuk keamanan overflow penuh gunakan minimal `64-bit` atau `65-bit` pada penjumlahan `nudge`.)*
2. **Penambahan `nudge`:**  
   `nudge = (prod >= 0) ? 64'sd1073741824 : -64'sd1073741823` *(yaitu `+2³⁰` jika positif/nol, `1 - 2³⁰` jika negatif)*  
   `num = prod + nudge`
3. **Pembagian `2³¹` dibulatkan ke NOL (bukan ke bawah!):**  
   `hi = (num + (num < 0 ? 64'sd2147483647 : 64'sd0)) >>> 31`  
   *(Geser aritmetika `>>>`. Rumus ini terverifikasi identik dengan `golden_pw.py`.)*
4. **Geser kanan dengan pembulatan ke terdekat (`r = rshift[co]`, model: `5..7`, dukung `0..31`):**
   ```text
   mask = (1 << r) - 1
   rem  = hi & mask
   thr  = (mask >> 1) + ((hi < 0) ? 1 : 0)
   rq   = (hi >>> r) + ((rem > thr) ? 1 : 0)
   ```
   *(Catatan: hati-hati tanda `signed` pada `hi` dan pastikan `>>>` adalah arithmetic right shift di Verilog!)*
5. **Tambah *zero-point* output & *clamp* (ReLU menyatu):**  
   `tmp = rq + zp_out` (model: `zp_out = -128`)  
   `y = (tmp < qmin) ? qmin : (tmp > qmax) ? qmax : tmp[7:0]` (model: `qmin = -128, qmax = 127`)

### 4.3 Data Vektor Uji `.hex` yang Sudah Ada & Terverifikasi

Lokasi: `reports/hex/pw_op<N>/` (semua satu nilai per baris, hex *two's complement* untuk bilangan negatif).

| Layer | Folder | `L` | `Cin` | `Cout` | `x.hex` | `w.hex` | `bias.hex` | `mult.hex` | `rshift.hex` | `expected.hex` | Rentang `bias_f` | Rentang `rshift` |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|---|
| **PW1** | `pw_op7` | 625 | 16 | 32 | 10.000 | 512 | 32 | 32 | 32 | **20.000** | `-895 .. 665` | `5 .. 7` |
| **PW2** | `pw_op16` | 312 | 32 | 64 | 9.984 | 2.048 | 64 | 64 | 64 | **19.968** | `-1.792 .. 4.534` | `5 .. 6` |
| **PW3** | `pw_op25` | 156 | 64 | 128 | 9.984 | 8.192 | 128 | 128 | 128 | **19.968** | `-3.661 .. 4.837` | `5 .. 6` |

- **Rentang `mult` (semua positif):** PW1 `1.081.977.186..2.089.459.782`, PW2 `1.092.116.044..2.129.883.857`, PW3 `1.075.119.678..2.136.278.961`.
- **Semua layer:** `zp_out = -128`, `qmin = -128`, `qmax = 127` (juga tertulis otomatis di `params.vh` masing-masing folder).
- **Lebar akumulator (`ACC_W`):** batas terburuk teoretis PW3 = `64 × 128 × 127 + 4.837 = 1.045.221` (muat di signed **22-bit**; teramati di simulasi ~18-bit). **Rekomendasi awal: gunakan `ACC_W = 32` bit** (aman dan rapi, boleh diperkecil belakangan sebagai optimasi area).
- **Tata letak alamat (*row-major*):**
  - `x[t*Cin + ci]` (int8, 2 digit hex)
  - `w[co*Cin + ci]` (int8, 2 digit hex)
  - `bias[co]`, `mult[co]` (int32, 8 digit hex)
  - `rshift[co]` (uint8, 2 digit hex)
  - `expected[t*Cout + co]` (int8, 2 digit hex)

### 4.4 Contoh Hitungan Nyata Terverifikasi (`pw_op7`, `t = 0`)
Dapat dipakai untuk mengecek pemahaman atau *sanity check* simulasi awal:
- **Input `x` (`t = 0`, 16 baris pertama `x.hex`):**  
  `[-4, -4, -2, -2, -2, -2, -3, -2, -13, -2, -4, -1, 16, -1, -2, 23]`
- **`co = 0` (baris ke-1 `expected.hex`):**
  - `w = [18, 12, 45, 2, -51, 21, -82, -1, 4, 21, -50, -21, -127, -11, 5, 10]`
  - `dot = -1580`, `bias = -837` → **`acc = -2417`**
  - `mult = 1461352129`, `rshift = 6` → `hi = -1645`, `rq = -26`
  - `rq + zp_out = -26 + (-128) = -154` → di-*clamp* ke **`-128` (`0x80`)** — cocok `expected.hex` baris 1!
- **`co = 1` (baris ke-2 `expected.hex`):**
  - `w = [17, -3, 23, 4, 39, -6, 19, 0, -58, 0, -99, 70, 49, 36, -12, 127]`
  - `dot = 4540`, `bias = 403` → **`acc = 4943`**
  - `mult = 1663962293`, `rshift = 6` → `hi = 3830`, `rq = 60`
  - `rq + zp_out = 60 + (-128) = -68` → **`-68` (`0xBC`)** — cocok `expected.hex` baris 2!

---

## 5. Pembagian Porsi Kerja 3 Orang (Setara & Paralel)

Seluruh akselerator **`pw_accel_top`** dibagi menjadi **3 modul utama** yang setara beban desain, RTL, dan simulasinya:

| Anggota | Modul Utama | File RTL & Simulasi | Tanggung Jawab Inti |
|---|---|---|---|
| **Orang 1** | **Unit Requantization & Aktivasi** | `rtl/pw_requant.v`<br>`sim/tb_pw_requant.v` | Implementasi 5 langkah aritmetika *requantization* Q31 + pembulatan ke nol + *rounding shift* + tambah `zp_out` + *clamp* `[qmin, qmax]`, ber-*pipeline* agar timing Vivado baik. |
| **Orang 2** | **Mesin Hitung MAC Parametrik** | `rtl/pw_mac_array.v`<br>`sim/tb_pw_mac.v` | Perkalian-penjumlahan `int8 × int8` dengan parameter `P` jalur paralel (awal `P = 1`, bisa diskalakan `4`/`16`), akumulator `ACC_W = 32` yang dimuat `bias_f` saat `first_ci`, serta *mux/serializer* jika `P > 1`. |
| **Orang 3** | **Memori BRAM, FSM Controller & Top** | `rtl/pw_mem.v`<br>`rtl/pw_ctrl.v`<br>`rtl/pw_accel_top.v`<br>`sim/tb_pw_top.v` | Memori BRAM sinkron (latensi baca **1 clock cycle**) untuk `x`, `w`, `bias`, `mult`, `rshift`, `y`; FSM + 3 *counter* (`t`, `co`, `ci`); *timing* sinyal valid/alamat; serta integrasi top-level & verifikasi penuh `op7`, `op16`, `op25`. |

---

## 6. Arsitektur & Draf Kontrak Sinyal Antar Modul *(Status: Draf — Kunci di Langkah 3)*

```mermaid
flowchart LR
    subgraph TOP["pw_accel_top (Top Level)"]
        direction LR
        subgraph O3["Orang 3: Memori & Kontrol"]
            CTRL["pw_ctrl\n(FSM + Counter t, co, ci)"]
            MEM["pw_mem\n(BRAM Sinkron, Latensi 1 clk)"]
        end
        subgraph O2["Orang 2: Datapath MAC"]
            MAC["pw_mac_array\n(P jalur MAC, ACC_W=32)"]
        end
        subgraph O1["Orang 1: Requantizer"]
            REQ["pw_requant\n(Q31 + Shift + Clamp)"]
        end

        CTRL -->|"x_addr, w_addr, p_addr"| MEM
        MEM -->|"x_rdata, w_rdata, bias_rdata"| MAC
        CTRL -->|"valid_in, first_ci, last_ci"| MAC
        MAC -->|"acc_valid, acc_out [31:0]"| REQ
        MEM -->|"mult_rdata, rshift_rdata\n(diselaraskan tunda)"| REQ
        CTRL -->|"cfg_zp_out, cfg_qmin, cfg_qmax"| REQ
        REQ -->|"out_valid, y_out [7:0]"| MEM
        CTRL -->|"y_we, y_addr"| MEM
    end
```

### Draf Tabel Port & Lebar Bit (Versi Awal `P = 1`)

> [!IMPORTANT]
> Gunakan tabel ini sebagai **titik awal diskusi Langkah 3**. Pastikan ketiga orang menyepakati **nama sinyal, lebar bit, *active-low reset*, dan *latency* pipeline** (misal berapa *clock cycle* tunda dari `acc_valid` ke `out_valid`) sebelum masuk ke penulisan RTL.

#### 1. `pw_requant` (Orang 1)
| Sinyal | Arah | Lebar | Tipe / Keterangan |
|---|---|---|---|
| `clk`, `rst_n` | in | 1 | Clock & reset aktif-rendah |
| `in_valid` | in | 1 | Pulsa/enable data masuk valid |
| `acc_in` | in | `[ACC_W-1:0]` (`32`) | `signed` — hasil akumulator + `bias_f` |
| `mult_in` | in | `[31:0]` | `signed` — pengali Q31 positif |
| `rshift_in` | in | `[4:0]` | unsigned — `0..31` (model: `5..7`) |
| `zp_out` | in | `[7:0]` | `signed` — model: `-128` |
| `qmin`, `qmax` | in | `[7:0]` | `signed` — model: `-128`, `127` |
| `out_valid` | out | 1 | Valid keluaran (sesuai latensi *pipeline* `REQ_LAT`) |
| `y_out` | out | `[7:0]` | `signed` — hasil akhir `int8` |

*(Catatan: untuk menyelaraskan `mult_rdata`, `rshift_rdata`, atau alamat tulis `y_addr`, sertakan juga sinyal *sideband* `co_in/co_out` atau tunda `y_addr` di `pw_ctrl` tepat sebesar latensi `MAC + REQ`.)*

#### 2. `pw_mac_array` (Orang 2)
| Sinyal | Arah | Lebar | Tipe / Keterangan |
|---|---|---|---|
| `clk`, `rst_n` | in | 1 | Clock & reset aktif-rendah |
| `in_valid` | in | 1 | `x_in` dan `w_in` valid di *cycle* ini |
| `first_ci` | in | 1 | `1` saat `ci == 0` → muat `bias_in` ke akumulator |
| `last_ci` | in | 1 | `1` saat `ci == Cin - 1` → kirim hasil akhir ke output |
| `x_in` | in | `[7:0]` | `signed` — input aktivasi (`broadcast` ke `P` jalur) |
| `w_in` | in | `[P*8-1:0]` | `signed` per 8-bit (`P` bobot paralel) |
| `bias_in` | in | `[P*ACC_W-1:0]` | `signed` per 32-bit (`P` bias terlipat) |
| `acc_valid` | out | 1 | Menandakan `acc_out` valid |
| `acc_out` | out | `[ACC_W-1:0]` | `signed` — keluaran serial ke 1 unit `pw_requant` |
| `acc_busy` *(opsional)* | out | 1 | Backpressure bila `P > 1` sedang mengantre |

#### 3. `pw_mem` & `pw_ctrl` → `pw_accel_top` (Orang 3)
- **Memori (`pw_mem`):**
  - `x_mem`: `10.240 × 8-bit` (alamat `14-bit`: `x_addr [13:0]`), baca sinkron **1 cycle**
  - `w_mem`: `8.192 × 8-bit` (alamat `13-bit`: `w_addr [12:0]`), baca sinkron **1 cycle**
  - `bias_mem`: `128 × 32-bit` (alamat `7-bit`: `p_addr [6:0]`), baca sinkron **1 cycle**
  - `mult_mem`: `128 × 32-bit` (alamat `7-bit`: `p_addr [6:0]`), baca sinkron **1 cycle**
  - `rshift_mem`: `128 × 8-bit` (alamat `7-bit`: `p_addr [6:0]`), baca sinkron **1 cycle**
  - `y_mem`: `20.480 × 8-bit` (alamat `15-bit`: `y_addr [14:0]`), tulis sinkron via `y_we`
- **Antarmuka kontrol `pw_accel_top`:**
  - `clk`, `rst_n`, `start`, `busy`, `done`
  - `cfg_cin [6:0]` (maks `64`), `cfg_cout [7:0]` (maks `128`), `cfg_len [9:0]` (maks `625`)
  - `cfg_zp_out [7:0]`, `cfg_qmin [7:0]`, `cfg_qmax [7:0]`
  - Port *preload/readback* (atau akses langsung di *testbench* via hierarchical `$readmemh` pada versi simulasi awal)

---

## 7. Struktur Folder Repo yang Disarankan (Hindari Konflik Git)

```text
SPO2-RTL/
├── models/                   # Model .tflite (JANGAN diubah)
├── reports/
│   ├── hex/                  # pw_op7/, pw_op16/, pw_op25/ (JANGAN diubah)
│   └── ...                   # layer_table.csv, model_spec.md, CSV Vela
├── tools/                    # Script Python golden model & ekspor
├── docs/
│   └── blok_diagram/         # Hasil blok diagram per modul, integrasi, top (Langkah 2, 6, 9)
├── rtl/
│   ├── pw_requant.v          # Milik Orang 1
│   ├── pw_mac_array.v        # Milik Orang 2
│   ├── pw_mem.v              # Milik Orang 3
│   ├── pw_ctrl.v             # Milik Orang 3
│   ├── pw_datapath.v         # Hasil integrasi Langkah 7 (MAC + Requant)
│   └── pw_accel_top.v        # Hasil integrasi Langkah 10 (Top Level)
└── sim/
    ├── tb_pw_requant.v       # Milik Orang 1 (Langkah 5)
    ├── tb_pw_mac.v           # Milik Orang 2 (Langkah 5)
    ├── tb_pw_ctrl_mem.v      # Milik Orang 3 (Langkah 5)
    ├── tb_pw_datapath.v      # Integrasi one-side-one-modul (Langkah 8)
    └── tb_pw_top.v           # Simulasi penuh op7, op16, op25 (Langkah 11)
```

### 7.1 Aturan Kolaborasi Git (Wajib Push ke Repo `SPO2-RTL`)

- **Repo utama (single source of truth):** `https://github.com/ahmdsaidi/SPO2-RTL.git`
- **Semua perubahan & penambahan file** (blok diagram di `docs/`, modul RTL di `rtl/`, *testbench* di `sim/`, script di `tools/`, dan pembaruan dokumen `.md`) **wajib di-commit dan di-push ke repo ini** agar ketiga anggota tim dan Antigravity di komputer masing-masing selalu memakai versi terbaru.
- **Alur rutin saat mulai & selesai kerja:**
  ```powershell
  # 1. Sebelum mulai bekerja, tarik perubahan terbaru tim
  git pull origin main

  # 2. Setelah membuat/mengubah file (cek dulu tidak ada file sampah)
  git status
  git add <file_atau_folder_yang_diubah>
  git commit -m "orangX-langkahY: deskripsi singkat perubahan"
  git push origin main
  ```
- **Pembagian branch (disarankan saat integrasi besar / kerja paralel):** bila sedang bereksperimen atau mengubah file yang dipakai bersama, buat branch terpisah per anggota (mis. `orang1/requant`, `orang2/mac`, `orang3/ctrl-mem`) lalu gabungkan ke `main` setelah lolos simulasi modul.
- **Yang JANGAN di-push (sudah diatur di `.gitignore`):** `.venv/`, `.venv-vela/`, file rahasia `.env`, data mentah MIMIC-III (`data/`, `*.hea`, `*.dat`), serta seluruh file keluaran Vivado (`*.xpr`, `*.sim/`, `*.runs/`, `*.jou`, `*.log`, `xsim.dir/`, `*.wdb`).
- **Jangan force-push (`git push --force`)** ke `main` tanpa kesepakatan seluruh tim.

---

## 8. Peta Alur Kerja 11 Langkah (Paralel & Bertahap)

```mermaid
flowchart TD
    S1["1. Tetapkan Porsi Modul\n(O1: Requant | O2: MAC | O3: Mem+Ctrl)"]
    S2["2. Blok Diagram Sendiri\n(O1, O2, O3 paralel)"]
    S3["3. Kunci Kontrak Sinyal Bersama\n(nama port, lebar bit, latency, reset)"]
    S4["4. Tulis RTL Modul Sendiri\n(O1, O2, O3 paralel)"]
    S5["5. Simulasi RTL Sendiri di Vivado\n(tb per modul)"]
    S6["6. Integrasi Blok Diagram\nOne-Side One-Modul"]
    S7["7. Integrasi RTL\nOne-Side One-Modul"]
    S8["8. Simulasi RTL\nOne-Side One-Modul"]
    S9["9. Integrasi Blok Diagram Top"]
    S10["10. Integrasi RTL Top\n(pw_accel_top.v)"]
    S11["11. Simulasi Top-Level Vivado\n(0 selisih: op7, op16, op25)"]

    S1 --> S2 --> S3 --> S4 --> S5 --> S6 --> S7 --> S8 --> S9 --> S10 --> S11
```

---

## 9. Rincian Tugas untuk Setiap Langkah (1 s.d. 11)

### Tahap A — Perancangan Modul Sendiri (Langkah 1–5)

| Langkah | Orang 1 (`pw_requant`) | Orang 2 (`pw_mac_array`) | Orang 3 (`pw_mem` + `pw_ctrl`) | Kriteria Selesai (Gate) |
|---|---|---|---|---|
| **1. Tetapkan porsi bagian modul** | Memegang logika *requantize* & saturasi. | Memegang jalur perkalian-penjumlahan `P` paralel & akumulator. | Memegang memori BRAM, FSM, alamat & integrasi top. | Ketiga orang sepakat daftar modul pada Bagian 5. |
| **2. Membuat blok diagram sendiri** | Gambar alur 5 langkah requantization (`mult → nudge → >>>31 → rshift → +zp → clamp`) dan letak register *pipeline*-nya. | Gambar jalur `x`, `w`, `bias`, pengali `int8×int8`, *adder*, mux `first_ci`, register `acc`, dan *serializer* (bila `P > 1`). | Gambar FSM (`IDLE → RUN → DRAIN → DONE`), 3 *counter* (`t, co, ci`), dan blok BRAM dengan tanda jeda baca **1 cycle**. | 3 diagram tersimpan di `docs/blok_diagram/`. |
| **3. Menentukan sinyal & segala yang dipakai** | **Rapat singkat bersama (30 menit):** kunci seluruh tabel port di Bagian 6, *active-low reset* (`rst_n`), konvensi `signed`, dan angka latensi *pipeline* (`REQ_LAT`, `MAC_LAT`, `MEM_LAT = 1`). | Sama. | Sama. | Dokumen kontrak sinyal terkunci; tidak ada nama/lebar bit yang beda. |
| **4. Membuat RTL modul sendiri** | Tulis `rtl/pw_requant.v`. Pastikan `>>>` bekerja pada operand `signed` dan uji lebar bit `prod`/`num`. | Tulis `rtl/pw_mac_array.v` dengan `parameter P = 1` dan `ACC_W = 32` (pakai `generate` agar siap `P > 1`). | Tulis `rtl/pw_mem.v` (format mudah disintesis jadi BRAM) dan `rtl/pw_ctrl.v` (menghasilkan alamat + *shift register* penyelarasan `valid`/`first_ci`/`last_ci`/`y_addr`). | Ketiga file lolos *Elaboration / Syntax Check* Vivado tanpa error/latch tak sengaja. |
| **5. Simulasi RTL sendiri** | Jalankan `sim/tb_pw_requant.v` di Vivado. Uji contoh `co=0` (`acc=-2417 → -128`), `co=1` (`acc=4943 → -68`), nilai ekstrem `-128/127`, serta vektor yang dihitung perilaku dari `pw_op7`. | Jalankan `sim/tb_pw_mac.v` di Vivado. Bandingkan `acc_out` dengan `bias[co] + sum(x*w)` dari `pw_op7` untuk beberapa `(t, co)`. | Jalankan `sim/tb_pw_ctrl_mem.v` di Vivado. Verifikasi jeda baca BRAM **1 cycle**, urutan `t/co/ci`, `first_ci`/`last_ci`, serta kondisi `done`. | **0 selisih** pada semua *unit test* modul masing-masing di waveform Vivado. |

### Tahap B — Integrasi *One-Side One-Modul* (Langkah 6–8)

Tujuan tahap ini adalah **menguji satu per satu sambungan antar modul** supaya jika terjadi selisih 1 *clock cycle* atau salah tanda *signed*, sumber bug langsung ketahuan (tidak tenggelam di top level).

| Sisi Integrasi | Pasangan Modul | Siapa yang Mengerjakan | Yang Diverifikasi (Langkah 6 → 7 → 8) |
|---|---|---|---|
| **Sisi 1 — *Datapath*** | `pw_mac_array` (O2) **↔** `pw_requant` (O1) → **`pw_datapath.v`** | **Orang 1 + Orang 2** | **L6:** Diagram sambungan `acc_valid`/`acc_out` + jalur tunda `mult`, `rshift`.<br>**L7:** Tulis `rtl/pw_datapath.v`.<br>**L8:** `sim/tb_pw_datapath.v` menyuapi data `x, w, bias, mult, rshift` dari `pw_op7` (tanpa FSM/BRAM dulu) → harus **`0 selisih`** vs `expected.hex`. |
| **Sisi 2 — *Memory & Control*** | `pw_ctrl` + `pw_mem` (O3) **↔** `pw_mac_array` (O2) *(tanpa `pw_requant` dulu)* | **Orang 3 + Orang 2** | **L6:** Diagram *timing* alamat BRAM → jeda 1 clk → masuk ke `pw_mac_array`.<br>**L7:** Gabung dalam wrapper uji sementara (atau langsung uji port keluar).<br>**L8:** Pastikan `acc_out` yang keluar saat `acc_valid == 1` cocok **100%** dengan hitungan perilaku `pw_op7` dan **tidak ada data `x`/`w` yang geser 1 cycle**. |

### Tahap C — Integrasi & Simulasi *Top Level* (Langkah 9–11)

- **Langkah 9 — Integrasi blok diagram *top*:**  
  Gabungkan diagram Sisi 1 dan Sisi 2 menjadi satu diagram utuh `pw_accel_top` (lengkap dengan latensi total dalam *cycle* dari `x_addr` keluar sampai `y_we` aktif).
- **Langkah 10 — Integrasi RTL modul *top*:**  
  Orang 3 (dibantu Orang 1 & 2 saat cek port) menyusun `rtl/pw_accel_top.v` yang menyambungkan `pw_ctrl`, `pw_mem`, `pw_mac_array`, dan `pw_requant`.
- **Langkah 11 — Simulasi di *top level* (Vivado):**  
  Jalankan `sim/tb_pw_top.v` menggunakan `$readmemh` dan `params.vh` untuk **ketiga layer penuh**:
  - **`pw_op7`** (`L=625, Cin=16, Cout=32`): wajib **0 selisih dari 20.000 nilai** `expected.hex`
  - **`pw_op16`** (`L=312, Cin=32, Cout=64`): wajib **0 selisih dari 19.968 nilai** `expected.hex`
  - **`pw_op25`** (`L=156, Cin=64, Cout=128`): wajib **0 selisih dari 19.968 nilai** `expected.hex`
  - *(Target bonus setelah lulus `P = 1`):* uji `P = 4` dan `P = 16`, lalu jalankan **Run Synthesis** untuk part `xck26-sfvc784-2LV-c` guna mencatat **LUT, FF, BRAM, DSP, dan estimasi frekuensi**.

---

## 10. Tips Praktis Vivado (Wajib Diperhatikan agar Tidak Terjebak Bug Klasik)

1. **Path file `.hex` di Vivado:** simulator Vivado menjalankan file di dalam subfolder `*.sim/sim_1/behav/xsim/`. Tambahkan semua file `.hex` dan `params.vh` sebagai **Simulation Sources**, atau pakai path absolut di `$readmemh` agar tidak terjadi pesan *cannot open file*.
2. **Hati-hati `signed` dan `>>>` di Verilog-2001:**  
   Jika **satu saja** operand dalam ekspresi (misalnya `nudge` atau `mask`) bertipe unsigned, seluruh ekspresi di Verilog bisa ikut dihitung sebagai **unsigned** sehingga `>>>` berubah menjadi geser logika (nol masuk dari kiri!). Selalu deklarasikan `reg/wire signed` dan gunakan literal bertanda (`64'sd...`, `32'sd...`).
3. **Jeda baca BRAM 1 *cycle*:**  
   Saat `pw_ctrl` mengeluarkan `x_addr` di *cycle* `k`, data `x_rdata` baru tersedia di *cycle* `k+1`. Maka sinyal kontrol `valid_in`, `first_ci`, dan `last_ci` yang masuk ke `pw_mac_array` **harus ikut ditunda 1 *cycle*** agar sejajar dengan `x_rdata` dan `w_rdata`.
4. **Penyelarasan `mult`, `rshift`, dan `y_addr`:**  
   Ketika `pw_mac_array` menyelesaikan `ci = Cin - 1` dan mengirim `acc_out` ke `pw_requant`, pastikan `mult`, `rshift`, dan alamat tulis `y_addr` yang dipasangkan adalah milik **`(t, co)` yang sama** (bukan `(t, co+1)`!). Gunakan *shift register* penyelarasan sederhana atau *latch* nilai `(t, co)` saat `last_ci`.
5. **Simpan konfigurasi proyek Vivado:** gunakan part **Kria KV260 (`xck26-sfvc784-2LV-c`)** sejak awal agar inferensi BRAM/DSP sesuai target.

---

## 11. Pertanyaan Terbuka (Untuk Didiskusikan dengan Mentor)

1. **CPU Host akhir:** apakah sistem akhir terhubung ke **PS ARM Cortex-A53 di Kria KV260** (bus AXI-Lite/AXI) atau **Cortex-M33** (board eksternal / *soft-core* di FPGA)?
2. **Benchmark di board Grove sebelumnya:** berjalan di CPU atau NPU Ethos-U55? Dan versi Vela berapa yang menghasilkan CSV di `reports/`?
3. **Lokasi perhitungan 9 fitur tabular** (dihitung di MCU/CPU dari sinyal mentah atau dikirim dari luar) serta kecocokan data MIMIC-III terhadap sensor fisik.
4. **Target penskalaan `P`:** cukup `P = 1` saja untuk lulus simulasi, atau diminta perbandingan `P = 1, 4, 16` beserta laporan sintesis Vivado?

---

## 12. Contoh Prompt Siap Pakai untuk Antigravity di Komputer Anggota Tim

Salin dan sesuaikan tanda `[...]`:

> Kamu adalah asisten rekayasa RTL untuk proyek akselerator SpO2 (target simulasi Vivado, FPGA Kria KV260 `xck26-sfvc784-2LV-c`).  
> Baca seluruh file `panduan_tim_dan_konteks_rtl.md` terlebih dahulu dan ikuti semua aturan di Bagian 0.  
> Peran saya adalah **[Orang 1 / Orang 2 / Orang 3]**, dan saat ini saya sedang mengerjakan **Langkah [nomor 1–11]: [nama langkah]**.  
> Bantu saya menyelesaikan langkah tersebut sesuai kontrak sinyal di Bagian 6, dengan verifikasi bit-exact `0 selisih` terhadap file `.hex` di `reports/hex/`. Jangan mengubah kontrak sinyal lintas modul tanpa konfirmasi saya.
