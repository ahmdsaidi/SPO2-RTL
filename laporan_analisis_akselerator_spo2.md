# Laporan Kemajuan: Analisis Awal Akselerator RTL untuk Estimator SpO2

Tanggal: 10 Desember 2026
Versi dokumen: 2 (menambahkan panduan untuk AI agent, spesifikasi implementasi, catatan keputusan beserta alasannya, dan milestone)
Disusun dari sesi analisis Ahmad bersama Claude, untuk dibagikan ke anggota tim dan AI agent yang melanjutkan pekerjaan.

---

## 0. Panduan untuk AI agent dan anggota tim (baca dulu)

Dokumen ini dibuat supaya pekerjaan bisa dilanjutkan oleh orang atau AI agent lain tanpa riwayat percakapan sebelumnya.

### 0.1 Misi

Mengimplementasikan blok akselerator RTL (Verilog) untuk layer *pointwise convolution* INT8 dari model SpO2, dengan target Kria KV260. Keluaran blok harus **identik bit per bit** dengan golden model Python (`golden_pw.py`). Pekerjaan RTL **belum dimulai**. Seluruh analisis dan acuan pengujian sudah tersedia.

### 0.2 Status saat ini

- Selesai: analisis model, draf pemilahan HW/SW, golden model untuk tiga layer pointwise, script ekspor hex (baru diuji pada data sintetis).
- Berikutnya: M3 (jalankan ekspor hex pada data model), M4 (klarifikasi hal terbuka), lalu M5 (RTL pertama). Detail ada di bagian 16.

### 0.3 Sumber kebenaran

Jika ada konflik antar sumber, ikuti urutan ini:

1. File model `01_final_spo2_model_hybrid_cnn_int8.tflite` dan keluaran TensorFlow Lite **kernel referensi** (`BUILTIN_REF`).
2. `golden_pw.py` dan vektor uji turunannya (`.npz`, `.hex`).
3. `model_spec.md` dan `layer_table.csv`.
4. Dokumen ini.

Angka dari CSV Vela adalah **estimasi**, bukan hasil pengukuran.

### 0.4 Aturan kerja

1. **Jangan mengubah repo Grove.** Ambil file dengan menyalin saja.
2. **Bedakan tingkat kepastian**: terverifikasi (sudah dijalankan dan outputnya terlihat), estimasi, atau asumsi. Jangan menyebut sesuatu terverifikasi sebelum dijalankan. Agent tidak punya akses ke board Grove maupun KV260, jadi minta pengguna menjalankan lalu menempel outputnya.
3. **Acuan pembanding adalah kernel referensi TFLite.** Kernel cepat milik PC berbeda +1 pada sebagian kecil nilai (0,1 sampai 0,4%). Itu bukan bug RTL.
4. **Toleransi nol.** Keluaran RTL harus sama persis dengan `expected.hex`.
5. **Jangan mengubah kuantisasi atau melipat BatchNorm** ke layer lain. Mengubah angka berarti kecocokan bit per bit hilang.
6. **Hal berstatus "Terbuka" atau "Draf" di bagian 15 jangan diputuskan sendiri.** Tanyakan ke Ahmad atau mentor, atau tulis asumsi yang dipakai secara eksplisit.
7. **Bahasa**: Indonesia sederhana. Anggota tim baru di machine learning, jadi definisikan istilah dan hindari perumpamaan berlebihan.
8. **Hemat penggunaan**: ekstrak informasi model sebagai teks (bukan tangkapan layar), dan minta pengguna menempel output apa adanya.
9. **Perbarui dokumen ini** setelah menyelesaikan atau mengubah sesuatu: status milestone (bagian 16), keputusan (bagian 15), dan hasil pengujian.

### 0.5 Lingkungan kerja

- Windows dengan PowerShell. Python 3.11.9 (panggil dengan `py -3.11`).
- Env analisis: `.venv` di folder `spo2-rtl` (TensorFlow 2.22.0, numpy 2.4.6, pandas 3.1.2).
- Aktifkan env dan jalankan script **dari folder `spo2-rtl`**:

```powershell
cd "D:\Kuliah\ICDeC\Magang Berdampak\SPO2\spo2-rtl"
.\.venv\Scripts\Activate.ps1
python tools\nama_script.py
```

- Jika aktivasi diblokir: `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`.
- Urutan penulisan yang benar: `python tools\x.py`, bukan `x.py python`.
- Path proyek mengandung spasi. Selalu beri tanda kutip.

### 0.6 Peta dokumen

| Butuh apa | Bagian |
|---|---|
| Konteks dan tujuan | 1, 2 |
| Arti istilah | 3 |
| Isi dan beban hitung model | 7, 8 |
| Hasil golden model | 10 |
| Spesifikasi untuk menulis RTL | 14 |
| Alasan di balik setiap keputusan | 15 |
| Rencana kerja dan kriteria selesai | 16 |
| Hal yang belum pasti | 12 |
| Cara melanjutkan | 17 |

---

## 1. Ringkasan

**Tujuan proyek.** Membuat blok akselerator (IP) dalam RTL untuk menjalankan model estimasi SpO2 dari sinyal PPG. Ini pembuatan baru, bukan porting. Platform target adalah Kria KV260.

**Arahan mentor.** Sebelum menulis RTL, pilah dahulu bagian sistem mana yang layak dijadikan hardware dan mana yang cukup tetap software.

**Yang sudah dikerjakan** (belum ada RTL yang ditulis):

1. Menyiapkan lingkungan Python di laptop.
2. Membaca isi model dan laporan Vela dari repo Grove.
3. Menghitung beban kerja (jumlah MAC) tiap layer model.
4. Menyusun draf keputusan: bagian mana masuk RTL dan mana tetap software.
5. Membuat dan menguji *golden model* (hitungan acuan) untuk tiga layer terberat. Hasilnya cocok persis dengan kernel referensi TensorFlow Lite.
6. Membuat script untuk mengubah vektor uji menjadi file hex untuk testbench Verilog.

**Temuan utama:**

- Model kecil: sekitar 2,5 juta MAC, bobot sekitar 42 KiB.
- Sekitar **91% hitungan** ada di tiga layer *pointwise convolution*. Layer ini berbentuk perkalian matriks dan paling cocok dijadikan RTL lebih dulu.
- Aritmetika INT8 satu layer pointwise sudah dibuktikan identik bit per bit dengan kernel referensi TFLite, sehingga bisa dijadikan acuan RTL.

**Belum terverifikasi** (lihat bagian 12): apakah benchmark di board Grove berjalan di CPU atau NPU, versi Vela yang dipakai, lokasi perhitungan 9 fitur, dan kecocokan data MIMIC-III dengan sensor di board.

---

## 2. Latar belakang

| Hal | Keterangan |
|---|---|
| Aplikasi | Estimator SpO2 dari sinyal PPG |
| Model | MobileNet-1D (Separable CNN) ditambah 9 fitur tabular |
| Data latih | MIMIC-III |
| Yang sudah ada | Benchmark di board Grove, notebook pelatihan, file model `.tflite`, CSV laporan Vela |
| Yang dibuat | Akselerator RTL (IP), target Kria KV260 |
| Fokus saat ini | Kecepatan belum jadi prioritas. Prioritas: (1) menentukan bagian yang layak jadi RTL, (2) desain yang mudah ditingkatkan kecepatannya nanti |

---

## 3. Glosarium istilah

Bagian ini menjelaskan istilah yang muncul di laporan. Penjelasannya sengaja singkat.

### 3.1 Aplikasi

- **SpO2**: persentase hemoglobin dalam darah yang membawa oksigen. Nilai sehat umumnya 95–100%.
- **PPG (photoplethysmography)**: metode optik. LED menyinari kulit dan sensor cahaya mengukur cahaya yang kembali. Volume darah berubah di setiap detak jantung, sehingga sinyalnya berdenyut. SpO2 dapat diperkirakan dari sinyal ini.
- **MIMIC-III**: basis data klinis publik dari pasien ICU, termasuk rekaman sinyal PPG. Dipakai sebagai data pelatihan.
- **Sinyal (waveform) dan window**: sinyal adalah deretan nilai sampel sensor menurut waktu. Window adalah potongan sinyal yang diberikan ke model dalam satu kali hitung. Di model ini window panjangnya 1250 sampel.

### 3.2 Machine learning

- **Model**: fungsi matematika yang punya banyak angka tetap (parameter). Model menerima input dan menghasilkan output.
- **Training dan inference**: *training* adalah proses mencari nilai parameter dari data berlabel (dilakukan di notebook). *Inference* adalah memakai model yang sudah jadi untuk menghitung output dari input baru. Yang dijalankan di board, dan yang akan dipercepat RTL, hanya inference.
- **Notebook**: dokumen berisi kode yang dijalankan bertahap, umumnya dipakai untuk eksperimen dan pelatihan model.
- **Layer**: satu tahap hitung dalam model. Output satu layer menjadi input layer berikutnya.
- **Bobot (weights) dan bias**: parameter hasil training. Bobot dikalikan dengan input, bias ditambahkan ke hasilnya.
- **Fitur (feature)**: angka ringkasan yang dihitung dari sinyal, misalnya tinggi puncak atau lebar gelombang. Model ini menerima sinyal mentah dan 9 fitur sekaligus (disebut *hybrid*). Input 9 fitur disebut input *tabular*.
- **CNN dan 1D-CNN**: model yang memakai konvolusi. Versi 1D dipakai untuk data berurutan seperti sinyal.
- **Konvolusi**: sebuah jendela kecil berisi bobot (*kernel*) digeser sepanjang sinyal. Di tiap posisi, nilai sinyal dalam jendela dikalikan bobot lalu dijumlahkan.
  - *Kernel size*: lebar jendela.
  - *Stride*: jarak geser tiap langkah. Stride 2 membuat keluaran setengah panjang.
  - *Padding*: penanganan tepi sinyal. `SAME` menambah nilai di tepi agar panjang terjaga, `VALID` tidak menambah.
  - *Channel*: jumlah angka per posisi. Misalnya 16 channel berarti 16 angka di setiap posisi.
- **Depthwise convolution**: setiap channel dikonvolusi sendiri-sendiri, tanpa dicampur dengan channel lain.
- **Pointwise convolution**: konvolusi dengan kernel 1x1. Di tiap posisi, semua channel input dicampur menjadi channel output. Secara matematis ini perkalian matriks.
- **Depthwise separable convolution**: depthwise diikuti pointwise. Hitungannya jauh lebih sedikit daripada konvolusi biasa. **MobileNet** adalah keluarga model yang memakai teknik ini.
- **ReLU**: fungsi aktivasi. Outputnya sama dengan input jika positif, dan 0 jika negatif.
- **BatchNorm (Batch Normalization)**: saat inference, ini hanyalah mengalikan tiap channel dengan satu konstanta lalu menambahkan konstanta lain. Di model ini muncul sebagai operator `MUL` dan `ADD` terpisah.
- **Pooling**: memperpendek sinyal. *Max pooling* mengambil nilai terbesar dalam tiap jendela. *Global average pooling* (operator `MEAN`) merata-ratakan seluruh posisi menjadi satu angka per channel.
- **Fully connected (FC)**: tiap output adalah jumlah dari semua input dikali bobot, ditambah bias. Ini perkalian matriks dengan vektor.
- **Concatenation**: menyambung dua vektor menjadi satu.
- **Softmax**: mengubah sejumlah angka menjadi probabilitas yang jumlahnya 1. Dipakai pada klasifikasi.
- **Klasifikasi dan regresi**: klasifikasi memilih satu kelas dari beberapa kelas (di sini 4 kelas). Regresi menghasilkan satu angka kontinu (di sini nilai SpO2).
- **Istilah evaluasi**:
  - *MAE*: rata-rata selisih mutlak antara prediksi dan nilai referensi.
  - *Bland-Altman*: analisis perbandingan dua pengukuran. Menampilkan *bias* (selisih rata-rata) dan *limits of agreement* (rentang tempat sebagian besar selisih berada, yaitu rata-rata ± 1,96 simpangan baku).
  - *Confusion matrix*: tabel jumlah prediksi benar dan salah untuk setiap kelas.
  - *Recall*: dari semua kasus yang benar-benar kelas X, berapa persen yang berhasil terdeteksi.
  - *Triage*: pengelompokan berdasarkan tingkat keparahan. Recall kelas kritis penting karena kasus parah yang terlewat berisiko.
  - *Data leakage*: data uji ikut terpakai saat training, misalnya pasien yang sama ada di data latih dan data uji. Akibatnya hasil terlihat lebih bagus dari kenyataan.

### 3.3 Kuantisasi

- **Kuantisasi**: mengubah angka desimal (float32) menjadi bilangan bulat kecil agar hemat memori dan hitungan, dengan sedikit kehilangan ketelitian. **INT8** adalah bilangan bulat 8-bit, rentangnya −128 sampai 127. **PTQ** (*post-training quantization*) adalah kuantisasi yang dilakukan setelah training.
- **Scale dan zero-point**: setiap tensor INT8 punya dua parameter. Nilai asli kira-kira `scale × (nilai_int8 − zero_point)`.
- **Per-channel**: bobot setiap channel keluaran punya scale sendiri.
- **Akumulator**: register tempat hasil perkalian dijumlahkan. Dibuat lebih lebar dari 8 bit supaya tidak meluap.
- **Requantization**: mengubah hasil penjumlahan (bilangan bulat besar) kembali ke INT8. Caranya mengalikan dengan faktor yang direpresentasikan sebagai pengali bilangan bulat 32-bit (format Q31) lalu menggeser bit ke kanan dengan pembulatan.
- **Clamp (saturasi)**: membatasi hasil ke rentang yang diizinkan (−128 sampai 127).
- **Bias terlipat (folded bias)**: kontribusi zero-point input dihitung lebih dulu dan digabung ke bias. Hasilnya, perkalian di hardware cukup memakai nilai INT8 apa adanya.

### 3.4 Format dan alat model

- **TensorFlow Lite dan `.tflite`**: format file model yang ringan untuk perangkat kecil.
- **Tensor**: array angka berdimensi banyak. Data antar layer berbentuk tensor.
- **Operator (op)**: satu operasi di dalam graf model, misalnya `CONV_2D` atau `FULLY_CONNECTED`.
- **Kernel referensi dan kernel optimasi**: TensorFlow Lite punya implementasi acuan yang sederhana dan implementasi cepat yang disesuaikan dengan CPU. Keduanya bisa berbeda kecil dalam pembulatan.
- **MAC (multiply-accumulate)**: satu perkalian ditambah satu penjumlahan ke total berjalan. Dipakai sebagai satuan ukuran banyaknya hitungan model.

### 3.5 Hardware

- **RTL**: deskripsi rangkaian digital pada tingkat register dan logika antar register, ditulis dengan Verilog atau VHDL.
- **IP (IP core)**: blok rangkaian yang bisa dipakai ulang dan dipasang ke sistem yang lebih besar.
- **Akselerator**: rangkaian khusus yang menjalankan satu jenis perhitungan lebih efisien daripada prosesor umum.
- **MCU, CPU, NPU**: MCU adalah mikrokontroler (prosesor kecil dengan memori dan periferal dalam satu chip). NPU adalah unit pemroses khusus untuk neural network.
- **Ethos-U55 dan Vela**: Ethos-U55 adalah NPU dari Arm untuk mikrokontroler. Vela adalah compiler Arm yang mengubah model `.tflite` agar bisa berjalan di Ethos-U, sekaligus menghasilkan laporan **estimasi** performa.
- **Cycle, latency**: cycle adalah satu siklus clock. Latency adalah waktu dari input masuk sampai hasil keluar.
- **Compute-bound dan memory-bound**: kecepatan dibatasi oleh banyaknya hitungan (compute-bound) atau oleh kecepatan akses memori (memory-bound).
- **Profiling**: mengukur bagian mana dari program yang memakan waktu atau sumber daya terbanyak.
- **Partisi HW/SW**: memutuskan bagian mana yang dijadikan hardware khusus dan bagian mana yang tetap software di prosesor.
- **FPGA dan Kria KV260**: FPGA adalah chip yang rangkaian digitalnya bisa diprogram ulang. KV260 adalah papan dengan chip Zynq UltraScale+ yang berisi prosesor ARM (disebut PS) dan FPGA (disebut PL).
  - *BRAM*: blok memori on-chip di FPGA. Pembacaannya sinkron: data muncul satu cycle setelah alamat diberikan.
  - *DSP slice*: blok perkalian-penjumlahan siap pakai di FPGA.
  - *AXI dan AXI-Lite*: standar bus antar blok dan prosesor. AXI-Lite versi sederhana untuk register kontrol.
- **Testbench dan `$readmemh`**: testbench adalah kode simulasi yang memberi input ke rangkaian dan memeriksa outputnya. `$readmemh` adalah perintah Verilog untuk memuat isi memori dari file teks berformat hex.
- **Golden model dan bit-exact**: golden model adalah implementasi acuan (di sini Python dengan bilangan bulat) yang hasilnya dianggap benar. Bit-exact berarti hasilnya sama persis sampai bit terakhir.

---

## 4. Bahan yang tersedia di repo Grove

- **Dua file model**: `01_final_spo2_model_hybrid_cnn_int8.tflite` dan `01_final_spo2_model_hybrid_cnn_int8_vela.tflite`. Menurut README repo, yang dipakai adalah file **tanpa** `_vela`. File `_vela` adalah hasil kompilasi Vela dengan operator yang dilebur menjadi operator NPU sehingga tidak bisa dianalisis per layer.
- **CSV Vela**: `01_final_spo2_model_hybrid_cnn_int8_summary_Ethos_U55_High_End_Embedded.csv`.
- **`requirements.txt`**: `tensorflow`, `numpy`, `pandas`, `matplotlib`, `scikit-learn`, `scipy`, `wfdb`, `heartpy`, `pyserial`. Tidak ada versi yang dikunci dan tidak ada Vela. `heartpy` adalah pustaka deteksi detak jantung dari sinyal PPG, `wfdb` membaca rekaman MIMIC, `pyserial` menandakan benchmark mengirim data lewat serial.
- **Notebook** dengan enam tahap (bagian 5).

---

## 5. Isi notebook

| No | Tahap | Keterangan | Relevansi untuk RTL |
|---|---|---|---|
| 1 | Pemrosesan sinyal dan ekstraksi 9 fitur morfologi | Menghitung 9 fitur dari sinyal PPG | Perlu dicek apakah dihitung di board (lihat bagian 12) |
| 2 | Split murni ganda (dual-input strict ordering) | Pembagian data latih dan uji untuk dua input | Perlu dicek kebocoran data (data leakage) |
| 3 | Arsitektur hybrid 1D-CNN + tabular | Definisi model | Sumber tabel layer |
| 4 | Evaluasi ISO 80601-2-61 dan Bland-Altman | Evaluasi akurasi | Dijadikan target akurasi |
| 5 | Evaluasi triage (confusion matrix, recall kritis) | Evaluasi klasifikasi | Dijadikan target akurasi |
| 6 | Kuantisasi PTQ INT8 multi-input dan ekspor ke Arm Ethos-U / Vela | Menghasilkan file `.tflite` | Sumber model yang dianalisis |

Catatan: standar ISO 80601-2-61 pada praktiknya mensyaratkan studi desaturasi terkontrol pada manusia, sedangkan MIMIC-III adalah data ICU retrospektif. Klaim kesesuaian ISO sebaiknya ditulis sebagai "mengacu pada kriteria akurasi ISO", bukan "memenuhi ISO".

---

## 6. Lingkungan kerja

**Mesin**: Windows, PowerShell.

| Komponen | Keterangan |
|---|---|
| Python | 3.11.9 (dipasang lewat `winget install Python.Python.3.11`, dipanggil dengan `py -3.11`) |
| Env analisis | `.venv` di folder `spo2-rtl`. Terkonfirmasi: TensorFlow 2.22.0, numpy 2.4.6, pandas 3.1.2 |
| Paket lain | `scipy`, `scikit-learn`, `matplotlib`, `jupyterlab`, `ipykernel`, `netron`, `wfdb`, `heartpy`, `pyserial`, `tflite` (diinstal sesuai panduan, belum semuanya dikonfirmasi lewat output) |
| Env Vela | `.venv-vela` **belum dibuat**. Belum dibutuhkan karena CSV Vela sudah ada. |

**Struktur kerja**

```
spo2-rtl/        <- repo tools Python (milik tim)
  .venv/
  models/        <- salinan model dari repo Grove
  reports/       <- CSV Vela, tabel, vektor uji
  tools/         <- script analisis
grove-repo/      <- repo Grove, tidak diubah
```

Repo Grove punya spesifikasi sendiri yang tidak bisa disamakan, jadi dibiarkan utuh. Hubungan antar keduanya hanya lewat file yang disalin (`.tflite` dan CSV).

**Masalah yang pernah muncul di Windows**

- `Python was not found`: Python belum terpasang. Solusinya instal Python 3.11 dan buka PowerShell baru.
- Aktivasi venv diblokir: jalankan sekali `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`.
- Script harus dijalankan dengan `python tools\nama.py` dari folder `spo2-rtl`, bukan sebaliknya.

---

## 7. Temuan dari laporan Vela (CSV)

| Besaran | Nilai |
|---|---|
| Konfigurasi | Ethos_U55_128 |
| Clock | 500 MHz |
| Total MAC | 2.508.408 |
| Cycle NPU | 197.520 |
| Cycle total | 209.007 |
| Memori kerja (SRAM) | sekitar 42 KiB |
| Bobot asli | 42.832 |
| Estimasi waktu inferensi | 0,418 ms |

Penting: angka ini **estimasi Vela**, bukan hasil ukur di board.

Pembacaan:

- **Rasio pemakaian NPU rendah.** Rata-rata hanya sekitar 12,7 MAC per cycle (2.508.408 / 197.520), padahal NPU 128 mampu 128 MAC per cycle. Pemakaian sekitar 10%. Layer depthwise dan jumlah channel yang kecil menyulitkan pengisian array yang lebar. Ini indikasi bahwa **array MAC yang besar tidak berguna untuk model ini**.
- **Cenderung compute-bound.** Cycle NPU sekitar 94,5% dari total, jadi sebagian besar waktu dipakai menghitung, bukan menunggu memori.
- **Ukuran memori kecil.** Model dan memori kerjanya muat di memori on-chip.

---

## 8. Struktur model

### 8.1 Input dan output

| Tensor | Bentuk | Tipe | Scale, zero-point |
|---|---|---|---|
| Input sinyal | [1, 1250, 1] | int8 | 0,04363; 7 |
| Input tabular | [1, 9] | int8 | 0,08734; −98 |
| Output 1 | [1, 4] (softmax) | int8 | 0,00390625; −128 |
| Output 2 | [1, 1] | int8 | 0,39098; −128 |

Interpretasi (belum dikonfirmasi dari kode notebook): output 4 nilai adalah klasifikasi triage dan output 1 nilai adalah regresi SpO2. Panjang window 1250 sampel kemungkinan 10 detik pada 125 Hz, jika sesuai frekuensi sampling MIMIC.

### 8.2 Alur

```
Cabang sinyal:
  conv awal (kernel 7, stride 2, 1 -> 16 channel, ReLU) -> BatchNorm
  -> Blok 1: depthwise (k=5) -> pointwise 16->32 (ReLU) -> max pool -> BatchNorm
  -> Blok 2: depthwise (k=5) -> pointwise 32->64 (ReLU) -> max pool -> BatchNorm
  -> Blok 3: depthwise (k=3) -> pointwise 64->128 (ReLU)
  -> global average pooling  (128 nilai)

Cabang tabular:
  FC 9 -> 16 (ReLU) -> BatchNorm  (16 nilai)

Gabung: concatenation (128 + 16 = 144)
  -> FC 144->64 (ReLU) -> FC 64->32 (ReLU) -> FC 32->4 -> softmax
                                           -> FC 32->1
```

Catatan: pada cabang tabular, nama tensor menunjukkan bahwa `MUL` + `ADD` adalah BatchNorm yang tidak terlipat ke layer lain. Pada cabang konvolusi hal yang sama diasumsikan. Di cabang sinyal, panjang data 1250 menjadi 625 (setelah conv awal), 312, dan 156 (setelah max pooling).

### 8.3 Beban hitung per layer

| idx | Operator | Bentuk | MAC | Porsi |
|---|---|---|---|---|
| 1 | CONV_2D (awal) | 1250x1 -> 625x16 | 70.000 | 2,9% |
| 6 | DEPTHWISE | 625x16 | 50.000 | 2,0% |
| 7 | CONV_2D 1x1 (PW1) | 625x16 -> 625x32 | 320.000 | 13,1% |
| 15 | DEPTHWISE | 312x32 | 49.920 | 2,0% |
| 16 | CONV_2D 1x1 (PW2) | 312x32 -> 312x64 | 638.976 | 26,1% |
| 24 | DEPTHWISE | 156x64 | 29.952 | 1,2% |
| 25 | CONV_2D 1x1 (PW3) | 156x64 -> 156x128 | 1.277.952 | 52,2% |
| 28, 32, 33, 34, 36 | FULLY_CONNECTED | kecil | 11.568 (total) | 0,5% |
| | **Total (hitungan sendiri)** | | **2.448.368** | |

Ringkasan per jenis: pointwise 2.236.928 MAC (**91,4%**), depthwise 129.872 (5,3%), conv awal 70.000 (2,9%), FC 11.568 (0,5%).

Total versi Vela adalah 2.508.408. Selisih sekitar 60 ribu kira-kira setara jumlah elemen operasi `MUL` dan `ADD` (sekitar 60 ribu), tetapi penyebab pastinya belum diverifikasi.

### 8.4 Detail yang relevan untuk hardware (dari `model_spec.md`)

- Ketiga pointwise: kernel 1x1, stride 1, tanpa padding (`VALID`), ReLU menyatu, bobot INT8 per-channel (zero-point 0), bias int32.
- Depthwise: kernel 5, 5, dan 3, stride 1, padding `SAME`, tanpa aktivasi.
- Conv awal: kernel 7, stride 2, `SAME`, ReLU.
- Max pooling: jendela 1x2, stride 2.
- Concatenation: kedua input punya scale dan zero-point yang sama dengan keluarannya (0,01433; −74), jadi tidak butuh requantization.
- `EXPAND_DIMS` dan `RESHAPE` hanya mengubah bentuk data (konvolusi 1D ditulis sebagai 2D dengan tinggi 1) dan tidak butuh hardware.
- Output regresi memakai scale 0,391 sehingga resolusinya sekitar 0,39 satuan. Perlu dicek dengan kode notebook bagaimana nilai ini dipetakan ke SpO2.

---

## 9. Draf keputusan partisi HW/SW

**Status: draf awal, belum dibahas dengan mentor.** Pemilahan memakai persen MAC sebagai pendekatan. Persen MAC belum sama dengan persen waktu, karena depthwise pada hardware lebar bisa memakan waktu lebih besar daripada porsi MAC-nya.

| Blok | Keputusan awal | Alasan |
|---|---|---|
| Pointwise conv (3 layer) | **RTL, prioritas 1** | 91% MAC, bentuk perkalian matriks, teratur |
| Depthwise (3 layer), conv awal | RTL, prioritas 2 | 8% MAC, pola jendela geser 1D |
| Max pool, BatchNorm (MUL/ADD), requantization | Ikut aliran data RTL, menyusul | Murah, tetapi menjaga data tetap di chip |
| Global average pooling (MEAN) | Ditunda | Operasi kecil |
| FC, softmax, concat | Software | Hanya 0,5% MAC |
| EXPAND_DIMS, RESHAPE | Tidak perlu | Hanya metadata |
| Preprocessing dan 9 fitur | Software | Belum dicek, kemungkinan banyak percabangan |

Iterasi pertama RTL: hanya pointwise conv.

---

## 10. Golden model

### 10.1 Tujuan

Sebelum menulis RTL, dibuat versi Python dengan bilangan bulat murni untuk satu layer pointwise, lalu hasilnya dibandingkan dengan keluaran TensorFlow Lite untuk layer yang sama. Jika identik sampai bit terakhir, resep hitungannya benar dan bisa ditiru di RTL.

Resep per layer pointwise:

```
acc  = bias_terlipat[co] + jumlah( x[ci] * w[co][ci] )     (x apa adanya, INT8)
out  = clamp( requant(acc, pengali[co], geser[co]) + zp_out )
```

dengan `bias_terlipat = bias − zp_input × jumlah(bobot)`, dan pengali Q31 serta geser dihitung dari `scale_input × scale_bobot[co] / scale_output`.

### 10.2 Hasil

| Layer | Cin -> Cout | zp input | Selisih vs kernel **referensi** | Selisih vs kernel optimasi PC | Akumulator teramati |
|---|---|---|---|---|---|
| PW1 (op 7) | 16 -> 32 | −2 | **0 dari 100.000** | 360 (selalu +1) | −34.075 .. 34.089 (~17 bit) |
| PW2 (op 16) | 32 -> 64 | 5 | **0 dari 99.840** | 209 (selalu +1) | −61.063 .. 41.259 (~17 bit) |
| PW3 (op 25) | 64 -> 128 | 5 | **0 dari 99.840** | 103 (selalu +1) | −106.159 .. 50.732 (~18 bit) |

Parameter requantization (sama untuk ketiganya: zp output −128, clamp −128..127):

| Layer | Pengali Q31 | Geser kanan |
|---|---|---|
| PW1 | 1.081.977.186 .. 2.089.459.782 | 5 .. 7 |
| PW2 | 1.092.116.044 .. 2.129.883.857 | 5 .. 6 |
| PW3 | 1.075.119.678 .. 2.136.278.961 | 5 .. 6 |

### 10.3 Kesimpulan

- Golden model **cocok persis** dengan kernel referensi TFLite di ketiga layer. Trik bias terlipat terbukti identik dengan perhitungan asli.
- Kernel cepat milik PC berbeda +1 pada sebagian kecil nilai (0,1–0,4%). Ini perbedaan pembulatan. Untuk proyek ini yang ditiru adalah kernel referensi. Menurut pemahaman kami, CMSIS-NN dan Ethos-U dirancang sesuai semantik referensi, tetapi ini perlu dikonfirmasi dari dokumentasi.
- Pengujian memakai input acak dan sinus. Cukup untuk membuktikan aritmetika, tetapi bukan pengujian akurasi model pada data PPG asli.
- **Lebar akumulator**: nilai teramati sekitar 18 bit. Batas terburuk teoretis dari perkalian saja pada PW3 adalah 64 x 128 x 127 ≈ 1,04 juta (22 bit bertanda), belum termasuk bias terlipat. Usulan: mulai dengan 32 bit, perkecil (misalnya 24 bit) setelah rentang bias terlipat diperiksa. Script `export_hex.py` mencetak rentang itu.

---

## 11. Draf arsitektur RTL v1 (Kria KV260)

Status: usulan awal untuk dibahas, belum ada kode RTL.

- **Satu blok untuk tiga layer.** Ukuran (Cin, Cout, panjang) diatur lewat register. Batas maksimum: Cin 64, Cout 128, panjang 625.
- **Cara hitung.** Untuk tiap posisi, satu nilai input disiarkan ke **P unit MAC**, masing-masing mengurus satu channel keluaran dengan akumulatornya sendiri. Akumulator diisi awal dengan bias terlipat.
- **Skala kecepatan lewat satu parameter P.** Total cycle = total MAC / P. Pointwise total 2.236.928 MAC: P=1 sekitar 2,24 juta cycle, P=16 sekitar 140 ribu cycle.
- **Unit requantization.** Akumulator x pengali Q31, geser kanan dengan pembulatan, tambah zp output, clamp. Satu unit dipakai bergantian oleh semua jalur MAC, karena hanya dibutuhkan sekali setiap Cin cycle per channel.
- **Memori.** Bobot maksimum 8 KiB, buffer input sekitar 10 KB, keluaran sekitar 20 KB, ditambah tabel bias, pengali, dan geser per channel (maksimum 128 entri). Dipetakan ke BRAM yang membaca sinkron (latensi 1 cycle), dan controller dirancang dengan latensi itu.
- **DSP.** Perkalian 8x8 dipetakan ke DSP slice. Perkalian requantization lebih lebar sehingga memakai beberapa DSP.
- **Antarmuka.** Prosesor ARM (PS) sebagai host lewat AXI: AXI-Lite untuk register kontrol, BRAM atau AXI untuk data. Detailnya diputuskan setelah inti komputasi jadi.
- **Di v1, layer lain tetap software.** Tiap layer pointwise memerlukan pemindahan data ke blok dan kembali. Biaya ini dicatat, tetapi belum jadi masalah karena kecepatan bukan prioritas.

Urutan pembangunan yang disarankan: (1) unit requantization, (2) satu jalur MAC, (3) controller loop, masing-masing diuji dengan vektor hex dari golden model.

---

## 12. Hal yang belum terverifikasi dan pertanyaan terbuka

1. **Benchmark di Grove berjalan di CPU atau NPU?** README repo memakai file tanpa `_vela`, sehingga kemungkinan berjalan di CPU. Jika benar, latency benchmark adalah baseline CPU, dan angka di CSV Vela adalah estimasi pembanding, bukan hasil ukur. Cara cek: cari jejak `ethosu` di firmware (op resolver dan inisialisasi driver). Tipe board Grove juga perlu dipastikan.
2. **Versi Vela** tidak tercantum di mana pun di repo. Angka cycle versi lain bisa sedikit bergeser, sedangkan jumlah MAC seharusnya sama.
3. **Lokasi perhitungan 9 fitur.** Apakah dihitung di board dari PPG mentah (kemungkinan memakai `heartpy`) atau diberikan dari luar. Jika dihitung di board, benchmark Grove harus mencakup biayanya.
4. **Kecocokan data.** MIMIC-III adalah sinyal ICU. Frekuensi sampling, panjang gelombang LED, dan noise sensor di board kemungkinan berbeda. Ini batasan akurasi, bukan hambatan RTL.
5. **Kebocoran data pada split** (tahap 2 notebook) belum diperiksa. Perlu dipastikan split dilakukan per pasien.
6. **Konfirmasi semantik referensi** untuk CMSIS-NN dan Ethos-U (bagian 10.3).
7. **Keputusan dengan mentor**: draf partisi (bagian 9), jenis antarmuka bus, dan batas HW/SW per layer.
8. **Penyebab selisih MAC** antara hitungan sendiri dan Vela (bagian 8.3).

---

## 13. Daftar file

| File | Fungsi |
|---|---|
| `01_final_spo2_model_hybrid_cnn_int8.tflite` | Model INT8 yang dianalisis |
| `01_final_spo2_model_hybrid_cnn_int8_vela.tflite` | Hasil kompilasi Vela (tidak dianalisis per layer) |
| `01_final_spo2_model_hybrid_cnn_int8_summary_Ethos_U55_High_End_Embedded.csv` | Ringkasan estimasi Vela |
| `requirements.txt` | Daftar paket repo Grove |
| `inspect_models.py` | Mencetak isi CSV, input/output model, dan daftar operator |
| `layer_table.py` | Menghitung MAC per layer, hasil di `layer_table.csv` |
| `export_spec.py` | Mengekstrak spesifikasi layer ke `model_spec.md` |
| `model_spec.md` | Spesifikasi graf dan bobot (stride, padding, aktivasi, kuantisasi) |
| `golden_pw.py` | Golden model integer untuk layer pointwise, dibandingkan dengan TFLite |
| `golden_pw_op7.npz`, `golden_pw_op16.npz`, `golden_pw_op25.npz` | Vektor uji golden (input, bobot, bias, tabel requantization, keluaran benar) |
| `export_hex.py` | Mengubah file `.npz` menjadi file hex untuk testbench |

Cara menjalankan (dari folder `spo2-rtl`, `.venv` aktif):

```powershell
python tools\inspect_models.py
python tools\layer_table.py
python tools\export_spec.py
python tools\golden_pw.py 7      # juga 16 dan 25
python tools\export_hex.py 7     # juga 16 dan 25
```

`export_hex.py` sudah diuji pada data sintetis, tetapi **belum dijalankan pada data model sebenarnya**.

---

## 14. Spesifikasi implementasi blok pointwise

Bagian ini cukup untuk menulis RTL tanpa membaca ulang model. Semua angka sudah diverifikasi lewat golden model, kecuali yang diberi tanda "usulan".

### 14.1 Fungsi

Untuk setiap posisi waktu `t` (0 sampai L−1) dan setiap channel keluaran `co` (0 sampai Cout−1):

```
acc[t][co] = bias_f[co] + SUM(ci = 0..Cin-1) ( x[t][ci] * w[co][ci] )
y[t][co]   = clamp( requant(acc[t][co], mult[co], rshift[co]) + zp_out, qmin, qmax )
```

`x` dan `w` adalah int8 bertanda dan dipakai apa adanya. Zero-point input **tidak dikurangkan** di hardware karena sudah terlipat ke `bias_f` (lihat keputusan K11).

### 14.2 Parameter tiap layer

| Layer | idx | Cin | Cout | L | zp input (sudah terlipat) | zp output | qmin | qmax | Ukuran bobot | Ukuran input | Ukuran keluaran |
|---|---|---|---|---|---|---|---|---|---|---|---|
| PW1 | 7 | 16 | 32 | 625 | −2 | −128 | −128 | 127 | 512 B | 10.000 B | 20.000 B |
| PW2 | 16 | 32 | 64 | 312 | 5 | −128 | −128 | 127 | 2.048 B | 9.984 B | 19.968 B |
| PW3 | 25 | 64 | 128 | 156 | 5 | −128 | −128 | 127 | 8.192 B | 9.984 B | 19.968 B |

Nilai `qmin` = −128 karena ReLU menyatu dan zero-point keluaran −128: pemotongan ReLU sama dengan saturasi int8 biasa. Nilai `bias_f`, `mult`, dan `rshift` per channel ada di file hex (bagian 14.4).

### 14.3 Requantization (urutan yang harus ditiru persis)

`mult[co]` (int32 positif, 2^30 ≤ mult < 2^31) dan `rshift[co]` sudah dihitung offline dan tersimpan di `mult.hex` dan `rshift.hex`. Langkah di hardware:

1. `prod = acc * mult`. Bertanda, lebar 64 bit (`acc` diperluas tanda ke 32 bit).
2. `nudge = (prod >= 0) ? 2^30 : (1 - 2^30)`, lalu `num = prod + nudge`.
3. `hi = trunc(num / 2^31)`. Pembagian ini dibulatkan **ke nol**, bukan ke bawah. Bentuk yang ramah RTL: `hi = (num + (num < 0 ? 2^31 - 1 : 0)) >>> 31` dengan geser aritmetika. Rumus ini sudah diuji identik dengan golden model pada 400.000 nilai acak dan beberapa kasus tepi.
4. Geser kanan dengan pembulatan ke terdekat sebanyak `r = rshift[co]`:
   ```
   mask = 2^r - 1
   rem  = hi & mask
   thr  = (mask >> 1) + (hi < 0 ? 1 : 0)
   res  = (hi >>> r) + (rem > thr ? 1 : 0)
   ```
   `>>>` adalah geser aritmetika. Pada model ini `r` bernilai 5 sampai 7. Dukung 0 sampai 31 agar generik.
5. `res = res + zp_out`, clamp ke `[qmin, qmax]`, ambil 8 bit bawah sebagai int8.

### 14.4 Format data (file hasil `export_hex.py`)

Lokasi: `reports\hex\pw_op<N>\` (N = 7, 16, atau 25). Satu nilai per baris, hex, bilangan negatif dalam two's complement.

| File | Isi | Lebar | Alamat |
|---|---|---|---|
| `x.hex` | input | int8 (2 digit) | `t*CIN + ci` |
| `w.hex` | bobot | int8 (2 digit) | `co*CIN + ci` |
| `bias.hex` | bias terlipat | int32 (8 digit) | `co` |
| `mult.hex` | pengali Q31 | int32 (8 digit) | `co` |
| `rshift.hex` | geser kanan | 8 bit (2 digit) | `co` |
| `expected.hex` | keluaran yang benar | int8 (2 digit) | `t*COUT + co` |
| `params.vh` | `PW_L`, `PW_CIN`, `PW_COUT`, `PW_ZP_OUT`, `PW_QMIN`, `PW_QMAX` | - | - |

Pemakaian di Verilog:

```verilog
`include "params.vh"
reg signed [7:0]  x_mem   [0:PW_L*PW_CIN-1];
reg signed [31:0] bias_mem[0:PW_COUT-1];
initial begin
    $readmemh("x.hex", x_mem);
    $readmemh("bias.hex", bias_mem);
end
```

Di Vivado, tambahkan file `.hex` sebagai *simulation source* atau gunakan path absolut, kalau tidak simulator tidak menemukannya.

### 14.5 Usulan antarmuka modul (draf, belum disepakati)

Parameter: `P` (jumlah jalur MAC, awal 1), `ACC_W` (awal 32), `CIN_MAX = 64`, `COUT_MAX = 128`, `L_MAX = 625`.

| Kelompok | Sinyal |
|---|---|
| Kontrol | `clk`, `rst_n`, `start`, `busy`, `done` |
| Konfigurasi | `cfg_cin`, `cfg_cout`, `cfg_len`, `cfg_zp_out`, `cfg_qmin`, `cfg_qmax` |
| Port baca | untuk `x`, `w`, `bias`, `mult`, `rshift`: alamat keluar, data masuk satu cycle kemudian |
| Port tulis | keluaran `y`: alamat, data int8, write enable |

### 14.6 Waktu dan sumber daya

- Jumlah cycle ≈ `L * ceil(Cout / P) * Cin` ditambah overhead pipeline. Pada P=1: PW1 320.000, PW2 638.976, PW3 1.277.952 cycle.
- Memori on-chip di KV260 (BRAM) membaca **sinkron**: data muncul satu cycle setelah alamat. Controller dan pipeline harus memperhitungkannya.
- Perkalian int8 x int8 dipetakan ke DSP slice. Perkalian requantization jauh lebih lebar (akumulator x pengali 32-bit, hasil sampai 64 bit) dan memakai beberapa DSP. Karena requantization hanya terjadi sekali per `Cin` cycle per channel, **satu unit dipakai bergantian** oleh semua jalur MAC (usulan).
- Lebar akumulator: nilai teramati paling besar sekitar 18 bit. Batas terburuk dari perkalian pada PW3 adalah 64 x 128 x 127 ≈ 1,04 juta (22 bit bertanda), belum termasuk `bias_f`. Mulai dengan 32 bit, perkecil setelah milestone M3.

### 14.7 Verifikasi

Testbench: muat file hex, atur konfigurasi, beri `start`, tunggu `done`, lalu bandingkan setiap keluaran dengan `expected.hex` dan hitung jumlah selisih.

- **Lulus = 0 selisih** untuk ketiga layer (op 7: 20.000 nilai, op 16 dan 25: 19.968 nilai).
- Untuk P > 1, hasilnya harus sama persis dengan P = 1.
- Tambahkan uji tepi: input ekstrem (−128 dan 127) dan kasus saturasi ke −128 dan 127. Vektor tambahan bisa dibuat dengan memodifikasi input di `golden_pw.py`.
- Untuk menguji unit requantization secara terpisah (M5), hitung `acc` secara perilaku dari `x`, `w`, dan `bias` di testbench, atau tambahkan keluaran `acc.hex` ke `export_hex.py`.

### 14.8 Catatan untuk blok berikutnya (hipotesis, verifikasi dengan golden model sebelum menulis RTL)

- **Depthwise (padding SAME)**: kernel 5, 5, dan 3, stride 1. Di tepi sinyal, nilai di luar jangkauan sebaiknya diisi dengan zero-point input (bukan 0), agar trik bias terlipat tetap berlaku. Perlu dibuktikan lewat golden model.
- **Conv awal**: kernel 7, stride 2, padding SAME, 1 channel masuk, ReLU.
- **Max pool 1x2, stride 2**: ambil nilai maksimum. Pada `model_spec.md`, scale dan zero-point sebelum dan sesudah pool sama, sehingga kemungkinan tanpa requantization.
- **BatchNorm (MUL dan ADD)**: dua operasi elementwise, masing-masing dengan scale keluarannya sendiri. Tiru persis.
- **MEAN**: scale masukan dan keluaran berbeda, jadi ada requantization. Semantik rincinya harus diverifikasi dengan golden model.

---

## 15. Keputusan dan alasannya

Status: **Terkonfirmasi** (diputuskan mentor atau pengguna), **Terlaksana** (sudah dikerjakan), **Terverifikasi** (sudah diuji), **Draf** (usulan, belum disetujui), **Terbuka** (belum diputuskan).

### K1. Memilah dulu bagian mana yang jadi RTL sebelum menulis RTL
- Alasan: arahan mentor. Menulis hardware itu mahal, jadi usahanya diarahkan ke bagian yang paling banyak menanggung beban hitung. Bagian yang kecil porsinya tidak memberi manfaat berarti walau dipercepat.
- Status: Terkonfirmasi.

### K2. Analisis memakai model tanpa `_vela`
- Alasan: README repo menyebut file itu yang dipakai. Grafnya utuh, sehingga layer, kuantisasi, dan titik penggabungan bisa dibaca. Pada file `_vela`, operator dilebur menjadi operator NPU dan tidak bisa dianalisis per layer.
- Status: Terkonfirmasi.

### K3. Dua lingkungan terpisah, repo Grove tidak diubah
- Alasan: repo Grove punya spesifikasi yang tidak bisa disamakan. Hubungan keduanya hanya lewat file yang disalin (model dan CSV). Env Vela rencananya dipisah dari env TensorFlow agar tidak bentrok versi paket.
- Status: Terlaksana (`.venv-vela` belum dibuat karena belum dibutuhkan).

### K4. Python 3.11
- Alasan: didukung TensorFlow (3.10 sampai 3.12) dan cukup baru untuk Vela.
- Status: Terlaksana.

### K5. Kriteria pemilahan berdasarkan struktur (jumlah MAC, keteraturan), bukan waktu
- Alasan: kecepatan belum jadi prioritas. Prioritas pengguna adalah mengenali bagian yang cocok jadi RTL dan kemudahan menaikkan kecepatan nanti. Jumlah MAC cukup mewakili beban pada desain serial atau kecil, tetapi bukan pengganti pengukuran waktu pada hardware lebar.
- Status: Terkonfirmasi.

### K6. Informasi model diekstrak sebagai teks, bukan tangkapan layar
- Alasan: angka persis (bentuk, stride, scale), lebih ringan untuk diproses, dan lebih hemat penggunaan.
- Status: Terlaksana (`inspect_models.py`, `layer_table.py`, `export_spec.py`).

### K7. Iterasi pertama RTL hanya pointwise convolution
- Alasan: 91,4% MAC ada di tiga layer ini, bentuknya perkalian matriks yang teratur, tanpa padding atau stride, dan satu blok yang ukurannya bisa diatur melayani ketiganya. Risiko kecil dan hasilnya sudah menutup sebagian besar beban.
- Alternatif: seluruh backbone sekaligus (ditunda karena kompleksitas lebih besar).
- Status: Draf (pengguna menyetujui lanjut ke golden model, mentor belum meninjau).

### K8. Desain parametrik dengan P jalur MAC, mulai dari P=1
- Alasan: memenuhi prioritas "mudah ditingkatkan kecepatannya". Total cycle sama dengan total MAC dibagi P, dan hasil P>1 bisa langsung dibandingkan dengan P=1 yang sudah benar. Model ini juga kecil, dan NPU 128 MAC hanya terpakai sekitar 10%, jadi array besar tidak perlu.
- Status: Draf.

### K9. Golden model integer di Python dibuat sebelum RTL
- Alasan: RTL butuh acuan yang pasti. Dengan golden model, detail pembulatan dan trik penyederhanaan terbukti dulu di Python, dan vektor uji bisa langsung dipakai testbench.
- Status: Terlaksana.

### K10. Kernel referensi TFLite sebagai acuan, bukan kernel cepat PC
- Alasan: kernel cepat PC berbeda +1 pada sebagian kecil nilai (360, 209, dan 103 dari sekitar 100.000 untuk tiga layer), sedangkan golden model cocok 0 selisih dengan kernel referensi. Menurut pemahaman kami, CMSIS-NN dan Ethos-U dirancang sesuai semantik referensi, tetapi ini belum dikonfirmasi dari dokumentasi.
- Status: Terlaksana. Klaim tentang CMSIS-NN dan Ethos-U: Terbuka.

### K11. Zero-point input dilipat ke bias
- Alasan: nilai `zp_in x jumlah(bobot)` konstan per channel, jadi dihitung offline. MAC di hardware cukup `x * w`. Terbukti hasilnya identik dengan perhitungan asli pada semua uji.
- Status: Terverifikasi.

### K12. Pengali Q31 dan geser per channel dihitung offline
- Alasan: nilainya hanya bergantung pada scale di model, bukan pada data. Dihitung memakai cara yang sama dengan TensorFlow Lite sehingga cocok persis. Hardware cukup menyimpan tabel (maksimum 128 entri).
- Status: Terverifikasi.

### K13. Akumulator awal 32 bit, diperkecil setelah ada data
- Alasan: batas terburuk dari perkalian PW3 sekitar 22 bit, ditambah bias terlipat yang rentangnya belum diperiksa. 32 bit aman dan sederhana. Pengecilan hanya penghematan area.
- Status: Draf (menunggu M3).

### K14. Satu unit requantization dipakai bersama semua jalur MAC
- Alasan: requantization hanya dibutuhkan sekali per `Cin` cycle per channel, sedangkan perkaliannya lebar dan memakai beberapa DSP.
- Status: Draf.

### K15. BatchNorm (MUL dan ADD) tidak dilipat ke layer lain
- Alasan: melipat mengubah angka kuantisasi sehingga kecocokan bit per bit dengan file `.tflite` hilang. Ini bisa dipertimbangkan lagi nanti sebagai optimasi, dengan model yang dikuantisasi ulang.
- Status: Draf.

### K16. FC, softmax, dan concatenation tetap di software pada iterasi awal
- Alasan: FC hanya 0,5% MAC, softmax mahal di hardware untuk hanya 4 nilai, dan concatenation hanya penempatan data (scale kedua sisi sama).
- Status: Draf.

### K17. Vektor uji dalam format hex untuk `$readmemh`
- Alasan: simulator Verilog bisa langsung memuatnya, dan testbench membandingkan keluaran dengan `expected.hex`.
- Status: Terlaksana (`export_hex.py` diuji pada data sintetis, belum dijalankan pada data model).

### K18. Target platform Kria KV260
- Alasan: ditetapkan oleh pengguna. Dampaknya: memori dipetakan ke BRAM (baca sinkron), perkalian ke DSP slice, dan antarmuka ke prosesor ARM lewat AXI.
- Status: Terkonfirmasi.

### K19. Aritmetika diuji dengan input acak dan sinus, bukan data PPG asli
- Alasan: untuk membuktikan kebenaran aritmetika, isi data tidak penting selama mencakup rentang nilai yang luas. Batasannya: ini bukan uji akurasi model.
- Status: Terlaksana. Uji akurasi pada data nyata ada di M11.

### K20. Vela tidak dijalankan ulang, CSV yang ada dipakai
- Alasan: versi Vela tidak tercantum di repo mana pun. CSV yang ada sudah cukup untuk menilai ukuran model. Jika Vela dijalankan nanti, pakai versi terbaru lalu bandingkan `nn_macs` (harus sama) dan cycle (boleh sedikit berbeda).
- Status: Terlaksana. Versi Vela: Terbuka.

---

## 16. Milestone

Urutan ketergantungan: M0 → M1 → M2 → M3, M4 berjalan paralel dan harus selesai sebelum M9. Setelah itu M5 → M6 → M7 → M8 → M9. M10 dimulai setelah M7. M11 terakhir.

| ID | Nama | Status |
|---|---|---|
| M0 | Persiapan lingkungan dan bahan | Selesai |
| M1 | Analisis model dan draf pemilahan HW/SW | Selesai (menunggu tinjauan mentor) |
| M2 | Golden model layer pointwise | Selesai |
| M3 | Vektor uji hex pada data model | Siap dijalankan |
| M4 | Klarifikasi hal terbuka | Terbuka |
| M5 | Unit requantization di RTL | Belum |
| M6 | Inti pointwise serial (P=1) untuk satu layer | Belum |
| M7 | Controller, memori, dan tiga layer | Belum |
| M8 | Penskalaan P dan laporan sumber daya | Belum |
| M9 | Integrasi di KV260 | Belum |
| M10 | Perluasan ke blok lain | Belum |
| M11 | Validasi end-to-end dan dokumentasi akhir | Belum |

### M0. Persiapan lingkungan dan bahan (Selesai)
- Keluaran: `.venv`, struktur folder, salinan model dan CSV.
- Kriteria: TensorFlow, numpy, pandas dapat diimpor.

### M1. Analisis model dan draf pemilahan (Selesai)
- Keluaran: `inspect_models.py`, `layer_table.py`, `export_spec.py`, `layer_table.csv`, `model_spec.md`, bagian 7 sampai 9 dokumen ini.
- Kriteria: total MAC hitungan sendiri mendekati Vela (2.448.368 vs 2.508.408, terpenuhi). Tinjauan mentor masih menunggu.

### M2. Golden model layer pointwise (Selesai)
- Keluaran: `golden_pw.py`, `golden_pw_op7.npz`, `golden_pw_op16.npz`, `golden_pw_op25.npz`.
- Kriteria: 0 selisih terhadap kernel referensi pada ketiga layer (terpenuhi).

### M3. Vektor uji hex pada data model (Siap dijalankan)
- Tugas: jalankan `python tools\export_hex.py 7`, `16`, dan `25`.
- Keluaran: folder `reports\hex\pw_op7`, `pw_op16`, `pw_op25`; catatan rentang `bias_f` dan batas terburuk akumulator tiap layer.
- Kriteria: file terbentuk tanpa error (script memeriksa bias muat 32 bit dan tidak ada geser kiri), dan lebar akumulator diputuskan berdasarkan angka yang tercetak.

### M4. Klarifikasi hal terbuka (Terbuka)
- Tugas: jawab daftar di bagian 12 (benchmark di CPU atau NPU, tipe board Grove, lokasi perhitungan 9 fitur, split data per pasien, versi Vela). Tinjau draf pemilahan dan pilihan antarmuka bus bersama mentor.
- Kriteria: tiap item punya jawaban tertulis di bagian 12 atau 15.

### M5. Unit requantization di RTL (Belum)
- Keluaran: modul Verilog untuk langkah 14.3 dan testbench-nya.
- Kriteria: 0 selisih terhadap `expected.hex` pada ketiga layer, dengan `acc` dari perhitungan perilaku di testbench atau dari `acc.hex`.

### M6. Inti pointwise serial untuk satu layer (Belum)
- Keluaran: modul dengan satu MAC (P=1) dan akumulator yang diisi awal dengan `bias_f`, controller sederhana, testbench untuk op 7.
- Kriteria: 0 selisih pada 20.000 keluaran op 7. Jumlah cycle sesuai rumus bagian 14.6.

### M7. Controller, memori, dan tiga layer (Belum)
- Keluaran: blok dengan Cin, Cout, dan L yang bisa dikonfigurasi, memori yang terbaca sebagai BRAM oleh sintesis, testbench untuk op 7, 16, dan 25.
- Kriteria: 0 selisih pada ketiga layer; sintesis Vivado untuk KV260 berhasil tanpa error.

### M8. Penskalaan P dan laporan sumber daya (Belum)
- Keluaran: hasil untuk beberapa nilai P (misalnya 1, 4, 16), berupa tabel jumlah cycle, LUT, FF, BRAM, DSP, dan estimasi frekuensi.
- Kriteria: keluaran identik dengan P=1 untuk semua P yang diuji. Jumlah cycle mendekati `MAC / P`.

### M9. Integrasi di KV260 (Belum)
- Keluaran: IP dipasang di block design dengan prosesor ARM (AXI-Lite untuk kontrol, jalur data untuk memori), program uji di sisi prosesor.
- Kriteria: hasil di papan sama persis dengan golden model; latency terukur dicatat. Syarat: M4 selesai (pilihan bus dan batas HW/SW sudah diputuskan).

### M10. Perluasan ke blok lain (Belum)
- Urutan yang diusulkan: depthwise, max pooling, BatchNorm, conv awal, MEAN. Untuk tiap blok: buat golden model dan vektor uji dulu, baru RTL.
- Kriteria per blok: 0 selisih terhadap kernel referensi (lihat catatan 14.8).

### M11. Validasi end-to-end dan dokumentasi akhir (Belum)
- Keluaran: hasil akurasi pada data PPG nyata dibandingkan dengan target dari tahap 4 dan 5 notebook, laporan akhir.
- Kriteria: perbedaan akurasi antara versi float32, INT8 software, dan hardware tercatat dan dapat dijelaskan.

---

## 17. Langkah berikutnya dan cara melanjutkan

### 17.1 Untuk Ahmad (M3 dan M4)

```powershell
python tools\export_hex.py 7
python tools\export_hex.py 16
python tools\export_hex.py 25
```

Tempel ketiga output ke agent (atau catat di bagian 14.6). Lalu kerjakan butir M4 di bagian 12.

### 17.2 Untuk AI agent: contoh instruksi awal

> Kamu melanjutkan proyek akselerator RTL SpO2 (target Kria KV260). Baca seluruh `laporan_analisis_akselerator_spo2.md`, terutama bagian 0, 14, 15, dan 16. Ikuti aturan di bagian 0.4. Kerjakan milestone **[ID milestone]**. Jangan memutuskan hal berstatus Terbuka atau Draf tanpa bertanya. Laporkan hasil dengan output yang bisa diperiksa, dan perbarui status di dokumen.

### 17.3 Riwayat dokumen

- Versi 1: laporan analisis awal (bagian 1 sampai 13).
- Versi 2: menambahkan bagian 0 (panduan agent), 14 (spesifikasi implementasi), 15 (keputusan dan alasan), 16 (milestone), dan 17 (cara melanjutkan).
