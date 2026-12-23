# Bộ lọc IIR thông thấp trên FPGA

Butterworth bậc 2, **Fs = 10 kHz, Fc = 1 kHz**, chạy trên Arty A7-35T. CPU MicroBlaze đưa mẫu vào IP qua bus AXI4-Lite, rồi in kết quả ra UART.

![Luồng thực hiện](docs/img/flow.svg)

## Kết quả

![Đáp ứng tần số lõi cũ và lõi mới](docs/img/freq_response.png)

| Tần số | Lý thuyết | Lõi mới | Lõi cũ |
|---|---|---|---|
| 500 Hz | 0.973 | **0.973** | 0.067 |
| 1 kHz (Fc) | 0.707 | **0.707** | 0.068 |
| 3 kHz | 0.056 | **0.056** | 0.068 |

Số liệu đo bằng mô phỏng VHDL (GHDL), hai lõi dùng cùng tín hiệu vào. Lõi cũ chỉ nhân 0.0675 ở mọi tần số, tức là không lọc.

## Thông số

| | |
|---|---|
| Hệ số | `sos = [1 2 1 │ 1 −1.1430 0.4128]`, `g = 0.0675` |
| Cấu trúc | 1 khâu biquad Direct Form II, 5 tầng pipeline |
| Mẫu vào/ra | `sfix16_En15`, giá trị thực = số nguyên / 32768 |
| Hệ số / ô nhớ | `sfix18_En15` (chứa được ±4) / `sfix24_En23` |
| Độ trễ | 5 chu kỳ ở 100 MHz (50 ns) |
| Công cụ | Vivado / Vitis 2020.2, GHDL, Python (numpy, scipy, matplotlib) |

## Hệ thống

![Kiến trúc hệ thống](docs/img/system.svg)

| Địa chỉ | Thanh ghi | Ý nghĩa |
|---|---|---|
| `0x00` | CONTROL (ghi) | bit 1 = reset bộ lọc (ghi 2 rồi ghi 0) |
| `0x04` | DATA_IN (ghi) | mỗi lần ghi là 1 mẫu, tạo 1 xung `validIn` |
| `0x08` | DATA_OUT (đọc) | kết quả đã chốt, đã mở rộng dấu lên 32 bit |
| `0x0C` | STATUS (đọc) | bit 0 = `done` |

Block design trong Vivado (IIR_0 ở `0x44A00000`):

![Block design](docs/img/block_design.png)

## Lõi IIR

![Pipeline lõi IIR](docs/img/core.svg)

```
w[n] = g·x[n] − a1·w[n−1] − a2·w[n−2]
y[n] = b0·w[n] + b1·w[n−1] + b2·w[n−2]
```

Hệ số nhập vào VHDL là số nguyên bằng `round(hệ số × 32768)`: G = 2210, B = 32768 / 65536 / 32768, A1 = −37453, A2 = 13527. Chạy `python tools/iir_model.py` để in lại các số này.

## Mô phỏng

```bash
bash sim/run_sim.sh        # cần GHDL >= 3.0 và Python
python tools/make_plots.py # vẽ lại ảnh trong docs/img
```

| Testbench | Kiểm tra gì | Kết quả |
|---|---|---|
| `tb_iir_core` | lõi, 1900 mẫu (sin 250 Hz đến 4 kHz, bước nhảy, nhiễu) | **1900/1900 khớp từng bit** |
| `tb_iir_axi` | cả IP qua AXI, làm giống code C | **400/400 khớp từng bit** |

Đáp án (`sim/vectors.txt`) do mô hình bit-true trong `tools/iir_model.py` sinh ra. Muốn chạy bằng Vivado: Add Simulation Sources gồm 2 file `tb_*.vhd` và `vectors.txt`.

![Dạng sóng AXI](docs/img/axi_waveform.png)

![Sin 500 Hz và 3 kHz](docs/img/time_domain.png)

## Chạy trên board

1. Vivado: mở `vivado/iir_system.xpr` (IP Repository đã trỏ sẵn `ip/`) → IP Catalog → IIR → Edit in IP Packager → **Re-Package IP**.
2. Report IP Status → **Upgrade** IIR_0 → Generate Bitstream → Export Hardware (kèm bitstream).
3. Vitis: tạo Platform từ `.xsa` → Application project (Empty, standalone) → chép `vitis/src/*` vào `src/` → Build → Launch on Hardware. Mở terminal 9600 baud.

Kết quả phải in ra như sau (đã kiểm bằng code C chạy trên PC với bản giả lập IP):

```
=== TEST IIR: Butterworth bac 2, Fs 10 kHz, Fc 1 kHz ===
 f (Hz) | gain x1000 | mong doi | ket qua
    500 |        972 |      972 | DAT
   1000 |        706 |      706 | DAT
   3000 |         55 |       55 | DAT
10 mau dau 500 Hz: khop tung bit
Tong: 3/3 tan so dat
```

> Repo không chứa bitstream, `.xsa` và các thư mục `.gen/.runs/.ip_user_files`: đều là sản phẩm build, Vivado tự sinh lại ở bước 1–2.

## Đã sửa so với bản cũ

| Khâu | Sai | Sửa |
|---|---|---|
| Lõi (`src/iir_core.vhd`) | Tử số nhập trùng mẫu số. Kiểu `(1,16,15)` chỉ chứa ±1 nên a1 = −1.143 bị kẹp → lõi chỉ nhân 0.0675 | Viết lại biquad với hệ số đúng, hệ số 18 bit, ô nhớ 24 bit, có làm tròn và bão hòa |
| Wrapper (`hdl/IIR_v1_0_S_AXI.vhd`) | `validIn` nối bit 0 của 0x00 nên giữ mức 1 mãi; đầu ra không được chốt | Ghi 0x04 tạo 1 xung `validIn`; chốt kết quả vào 0x08; thêm cờ `done` ở 0x0C |
| Code C (`vitis/src/main.c`) | 10 mẫu, chỉ thử 500 Hz, coi "khác 0" là đạt | Thử 500 Hz / 1 kHz / 3 kHz, đo độ lợi, so với mô hình |
| Kiểm chứng | Không có testbench | Mô hình bit-true + 2 testbench GHDL |
| Báo cáo | Ghi bậc 4 | Thiết kế thực tế là bậc 2 (sos có 1 hàng) |

Nguồn gốc lỗi: cài đặt kiểu số trong IP Designer và kết quả UART của bản cũ.

<p>
<img src="docs/img/legacy_ip_designer_types.png" alt="Cài đặt kiểu số cũ trong IP Designer" height="230">
<img src="docs/img/legacy_uart_output.jpg" alt="Kết quả UART cũ" height="230">
</p>

Mã cũ được giữ trong [`legacy/matlab_hdl_v1`](legacy/matlab_hdl_v1) để so sánh.

## Thư mục

```
ip/IIR_1.0/           IP AXI4-Lite: src/iir_core.vhd (lõi), hdl/ (AXI), component.xml
vivado/               project Vivado 2020.2: iir_system.xpr (block design MicroBlaze)
vitis/src/            code C chạy trên MicroBlaze: main.c
sim/                  testbench (tb_iir_core, tb_iir_axi), vectors, run_sim.sh
tools/                iir_model.py (thiết kế, mô hình bit-true), make_plots.py
docs/img/             ảnh cho README
legacy/matlab_hdl_v1/ lõi, wrapper và code C bản cũ (MATLAB HDL Coder)
```
