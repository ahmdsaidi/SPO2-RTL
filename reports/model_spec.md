# Spesifikasi model (diekstrak otomatis)

EXPAND_DIMS dan RESHAPE dilewati (hanya mengubah bentuk data).

## Graf

| idx | op | in | out | stride | pad | act | window | out quant |
|---|---|---|---|---|---|---|---|---|
| 1 | CONV_2D | [1, 1, 1250, 1] | [1, 1, 625, 16] | 1x2 | SAME | RELU |  | s=0.105485, zp=-125 |
| 2 | MUL | [1, 1, 625, 16] | [1, 1, 625, 16] |  |  | NONE |  | s=0.140467, zp=-62 |
| 3 | ADD | [1, 1, 625, 16] | [1, 1, 625, 16] |  |  | NONE |  | s=0.126345, zp=-54 |
| 6 | DEPTHWISE_CONV_2D | [1, 1, 625, 16] | [1, 1, 625, 16] | 1x1 | SAME | NONE |  | s=0.243643, zp=-2 |
| 7 | CONV_2D | [1, 1, 625, 16] | [1, 1, 625, 32] | 1x1 | VALID | RELU |  | s=0.23043, zp=-128 |
| 10 | MAX_POOL_2D | [1, 1, 625, 32] | [1, 1, 312, 32] | 1x2 | VALID | NONE | 1x2 | s=0.23043, zp=-128 |
| 11 | MUL | [1, 1, 312, 32] | [1, 1, 312, 32] |  |  | NONE |  | s=0.150493, zp=-118 |
| 12 | ADD | [1, 1, 312, 32] | [1, 1, 312, 32] |  |  | NONE |  | s=0.144695, zp=-118 |
| 15 | DEPTHWISE_CONV_2D | [1, 1, 312, 32] | [1, 1, 312, 32] | 1x1 | SAME | NONE |  | s=0.379473, zp=5 |
| 16 | CONV_2D | [1, 1, 312, 32] | [1, 1, 312, 64] | 1x1 | VALID | RELU |  | s=0.249217, zp=-128 |
| 19 | MAX_POOL_2D | [1, 1, 312, 64] | [1, 1, 156, 64] | 1x2 | VALID | NONE | 1x2 | s=0.249217, zp=-128 |
| 20 | MUL | [1, 1, 156, 64] | [1, 1, 156, 64] |  |  | NONE |  | s=0.288845, zp=-123 |
| 21 | ADD | [1, 1, 156, 64] | [1, 1, 156, 64] |  |  | NONE |  | s=0.287473, zp=-123 |
| 24 | DEPTHWISE_CONV_2D | [1, 1, 156, 64] | [1, 1, 156, 64] | 1x1 | SAME | NONE |  | s=0.349308, zp=5 |
| 25 | CONV_2D | [1, 1, 156, 64] | [1, 1, 156, 128] | 1x1 | VALID | RELU |  | s=0.317176, zp=-128 |
| 27 | MEAN | [1, 156, 128] | [1, 128] |  |  |  |  | s=0.0143281, zp=-74 |
| 28 | FULLY_CONNECTED | [1, 9] | [1, 16] |  |  | RELU |  | s=0.0322507, zp=-128 |
| 29 | MUL | [1, 16] | [1, 16] |  |  | NONE |  | s=0.0146672, zp=-75 |
| 30 | ADD | [1, 16] | [1, 16] |  |  | NONE |  | s=0.0143281, zp=-74 |
| 31 | CONCATENATION | [1, 128] | [1, 144] |  |  |  |  | s=0.0143281, zp=-74 |
| 32 | FULLY_CONNECTED | [1, 144] | [1, 64] |  |  | RELU |  | s=0.023141, zp=-128 |
| 33 | FULLY_CONNECTED | [1, 64] | [1, 32] |  |  | RELU |  | s=0.0764324, zp=-128 |
| 34 | FULLY_CONNECTED | [1, 32] | [1, 4] |  |  | NONE |  | s=0.114753, zp=-66 |
| 35 | SOFTMAX | [1, 4] | [1, 4] |  |  |  |  | s=0.00390625, zp=-128 |
| 36 | FULLY_CONNECTED | [1, 32] | [1, 1] |  |  | NONE |  | s=0.390976, zp=-128 |

## Bobot

| idx | op | shape bobot | quant bobot | quant input | tipe bias |
|---|---|---|---|---|---|
| 1 | CONV_2D | [16, 1, 7, 1] | per-ch[16] s=0.00376..0.0172, zp=0 | s=0.0436252, zp=7 | int32 |
| 6 | DEPTHWISE_CONV_2D | [1, 1, 5, 16] | per-ch[16] s=0.0015..0.00742, zp=0 | s=0.126345, zp=-54 | int32 |
| 7 | CONV_2D | [32, 1, 1, 16] | per-ch[32] s=0.00642..0.0185, zp=0 | s=0.243643, zp=-2 | int32 |
| 15 | DEPTHWISE_CONV_2D | [1, 1, 5, 32] | per-ch[32] s=0.00283..0.0123, zp=0 | s=0.144695, zp=-118 | int32 |
| 16 | CONV_2D | [64, 1, 1, 32] | per-ch[64] s=0.00683..0.017, zp=0 | s=0.379473, zp=5 | int32 |
| 24 | DEPTHWISE_CONV_2D | [1, 1, 3, 64] | per-ch[64] s=0.00422..0.00959, zp=0 | s=0.287473, zp=-123 | int32 |
| 25 | CONV_2D | [128, 1, 1, 64] | per-ch[128] s=0.00775..0.0225, zp=0 | s=0.349308, zp=5 | int32 |
| 28 | FULLY_CONNECTED | [16, 9] | per-ch[16] s=0.00652..0.0183, zp=0 | s=0.0873432, zp=-98 | int32 |
| 32 | FULLY_CONNECTED | [64, 144] | per-ch[64] s=0.00172..0.0189, zp=0 | s=0.0143281, zp=-74 | int32 |
| 33 | FULLY_CONNECTED | [32, 64] | per-ch[32] s=0.0829..0.355, zp=0 | s=0.023141, zp=-128 | int32 |
| 34 | FULLY_CONNECTED | [4, 32] | per-ch[4] s=0.00412..0.0102, zp=0 | s=0.0764324, zp=-128 | int32 |
| 36 | FULLY_CONNECTED | [1, 32] | s=0.0242637, zp=0 | s=0.0764324, zp=-128 | int32 |
