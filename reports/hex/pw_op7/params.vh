// Dibuat otomatis dari golden_pw_op7.npz - jangan diedit manual
// Layout memori (row-major):
//   x        [t*PW_CIN  + ci]   int8
//   w        [co*PW_CIN + ci]   int8
//   bias     [co]               int32 (zero-point input sudah terlipat)
//   mult     [co]               int32 positif, format Q31
//   rshift   [co]               geser kanan setelah perkalian Q31
//   expected [t*PW_COUT + co]   int8
localparam integer PW_L      = 625;
localparam integer PW_CIN    = 16;
localparam integer PW_COUT   = 32;
localparam integer PW_ZP_OUT = -128;
localparam integer PW_QMIN   = -128;
localparam integer PW_QMAX   = 127;
