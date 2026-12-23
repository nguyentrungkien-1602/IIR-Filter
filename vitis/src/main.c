/******************************************************************************
 * Test bo loc IIR thong thap tren Arty A7 (MicroBlaze)
 * Butterworth bac 2, Fs = 10 kHz, Fc = 1 kHz
 *
 * Thanh ghi IP IIR (base XPAR_IIR_0_S_AXI_BASEADDR):
 *   0x00 CONTROL   bit 1 = reset mem (ghi 2 roi ghi 0)
 *   0x04 DATA_IN   mau vao sfix16_En15; moi lan ghi = 1 mau
 *   0x08 DATA_OUT  ket qua sfix16_En15 (da mo rong dau 32 bit)
 *   0x0C STATUS    bit 0 = done (co ket qua moi)
 * Gia tri thuc = so nguyen / 32768.
 *
 * Cach test:
 *   1. Dua sin 500 Hz, 1 kHz, 3 kHz vao (200 mau moi tan so).
 *   2. Do loi = sqrt(nang luong ra / nang luong vao), bo 100 mau dau.
 *   3. So voi gia tri tu mo hinh bit-true (tools/iir_model.py).
 *   4. 10 mau dau cua 500 Hz phai khop tung bit.
 * CPU dua mau nhanh hon thoi gian thuc; ket qua khong doi vi bo loc so
 * chi phu thuoc thu tu mau, khong phu thuoc thoi gian.
 ******************************************************************************/
#include "platform.h"
#include "xil_printf.h"
#include "xil_io.h"
#include "xil_types.h"
#include "xparameters.h"

#define IIR_BASE      XPAR_IIR_0_S_AXI_BASEADDR
#define REG_CONTROL   0x00
#define REG_DATA_IN   0x04
#define REG_DATA_OUT  0x08
#define REG_STATUS    0x0C

#define N_SAMPLES 200   /* 200 mau = 20 ms tin hieu o Fs 10 kHz */
#define N_SKIP    100   /* bo qua doan qua do */
#define TOL       2     /* sai so cho phep cua gain x1000 */

/* round(0.9 * 32767 * sin(2*pi*k/20)): 1 chu ky 500 Hz o Fs = 10 kHz.
 * Tan so f = 500*step lay mau thu (step*k) % 20. */
static const s16 sin_table[20] = {
         0,   9113,  17334,  23858,  28047,  29490,  28047,  23858,  17334,   9113,
         0,  -9113, -17334, -23858, -28047, -29490, -28047, -23858, -17334,  -9113 };

/* Gain mong doi x1000 (tu mo hinh bit-true). Ly thuyet: 0.973, 0.707, 0.056 */
static const struct { int f_hz; u32 expect; } tests[] = {
    { 500, 972 }, { 1000, 706 }, { 3000, 55 },
};

/* 10 dau ra dau tien cua 500 Hz, phai khop tung bit */
static const s16 expect_500[10] = { 0, 615, 3101, 7852, 13974, 20111, 24979, 27630, 27547, 24642 };

static void iir_reset(void)
{
    Xil_Out32(IIR_BASE + REG_CONTROL, 2);
    Xil_Out32(IIR_BASE + REG_CONTROL, 0);
}

/* Gui 1 mau, doi done, doc ket qua. Tra ve 0 neu thanh cong. */
static int iir_process(s16 x, s16 *y)
{
    Xil_Out32(IIR_BASE + REG_DATA_IN, (u32)(s32)x);
    for (int i = 0; i < 1000; i++) {
        if (Xil_In32(IIR_BASE + REG_STATUS) & 1) {
            *y = (s16)Xil_In32(IIR_BASE + REG_DATA_OUT);
            return 0;
        }
    }
    return -1;
}

static u32 isqrt64(u64 v)
{
    u64 r = 0, bit = (u64)1 << 62;
    while (bit > v) bit >>= 2;
    while (bit) {
        if (v >= r + bit) { v -= r + bit; r = (r >> 1) + bit; }
        else              { r >>= 1; }
        bit >>= 2;
    }
    return (u32)r;
}

int main(void)
{
    int n_tests = sizeof(tests) / sizeof(tests[0]);
    int pass = 0, bit_err = 0;

    init_platform();
    xil_printf("\r\n=== TEST IIR: Butterworth bac 2, Fs 10 kHz, Fc 1 kHz ===\r\n");
    xil_printf(" f (Hz) | gain x1000 | mong doi | ket qua\r\n");

    for (int t = 0; t < n_tests; t++) {
        int step = tests[t].f_hz / 500;
        u64 ex = 0, ey = 0;

        iir_reset();
        for (int k = 0; k < N_SAMPLES; k++) {
            s16 x = sin_table[(step * k) % 20], y;
            if (iir_process(x, &y)) {
                xil_printf("LOI: IP khong bao done (kiem tra dia chi, bitstream)\r\n");
                return -1;
            }
            if (t == 0 && k < 10 && y != expect_500[k]) bit_err++;
            if (k >= N_SKIP) {
                ex += (u64)((s32)x * x);
                ey += (u64)((s32)y * y);
            }
        }

        u32 gain = isqrt64(ey * 1000000ULL / ex);
        u32 diff = gain > tests[t].expect ? gain - tests[t].expect : tests[t].expect - gain;
        int ok = diff <= TOL;
        pass += ok;
        xil_printf(" %6d | %10d | %8d | %s\r\n", tests[t].f_hz, gain, tests[t].expect, ok ? "DAT" : "SAI");
    }

    xil_printf("10 mau dau 500 Hz: %s\r\n", bit_err ? "SAI" : "khop tung bit");
    xil_printf("Tong: %d/%d tan so dat\r\n", pass, n_tests);

    cleanup_platform();
    return 0;
}
