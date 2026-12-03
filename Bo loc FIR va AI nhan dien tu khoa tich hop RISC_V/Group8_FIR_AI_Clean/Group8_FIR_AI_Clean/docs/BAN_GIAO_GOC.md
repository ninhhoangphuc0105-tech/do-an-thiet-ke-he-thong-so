# Bàn giao: SoC RISC-V nhận diện lệnh giọng nói trên Tang Nano 20K (10/11/2026)

Bản này đưa toàn bộ phần **nhận diện giọng nói vào trong FPGA**: mạch tự nghe mic INMP441, lọc bằng FIR,
nhận diện `zero … six` và bật đèn, **không cần máy tính** khi chạy. CPU RISC-V và FIR 63 tap của nhóm được giữ;
UART và web thu âm qua mạch đã bỏ.

Mục lục: [1. Dùng ngay](#1-dùng-ngay) · [2. Cấu trúc thư mục](#2-cấu-trúc-thư-mục) ·
[3. Kiến trúc phần cứng](#3-kiến-trúc-phần-cứng) · [4. Luồng xử lý](#4-luồng-xử-lý-tín-hiệu) ·
[5. Mô hình AI](#5-mô-hình-ai) · [6. FIR và nhiễu](#6-bộ-lọc-fir-có-giúp-gì-không) ·
[7. Thu âm, train, build](#7-thu-âm-train-lại-build-lại) · [8. Kiểm chứng](#8-đã-kiểm-chứng--chưa-kiểm-chứng) ·
[9. So với bản trước](#9-thay-đổi-so-với-bản-trước-của-nhóm)

---

## 1. Dùng ngay

**Nối mic INMP441:** VDD→3V3, GND→GND, SCK→chân 73, WS→chân 74, SD→chân 72, L/R→GND (giống bản trước).

**Nạp:** Gowin Programmer → kênh JTAG (serial kết thúc bằng **A**) → thiết bị **GW2AR-18C** → **SRAM Program** →
chọn `FPGA\bitstream\group8_fir_ai.fs` → Program. Nạp SRAM nên rút nguồn là mất, mỗi lần cắm lại phải nạp lại.

**Thử:** chờ khoảng 1 giây yên lặng sau khi nạp (mạch học mức ồn của phòng), rồi nói từng từ cách mic 20–50 cm,
nghỉ khoảng 1 giây giữa hai từ. Khoảng 0,5 giây sau khi nói xong, 6 đèn đổi:

| Kết quả | 6 đèn |
|---|---|
| ZERO | tắt hết |
| ONE … SIX | sáng 1 … 6 đèn |
| UNKNOWN (từ khác / không đủ chắc) | 1 đèn chạy qua lại |
| SILENCE (âm quá nhỏ) | sáng dần từ giữa ra |

**Nút S2** đổi bộ lọc FIR, **đèn RGB** báo bộ lọc đang dùng:

| Đèn RGB | Bộ lọc | |
|---|---|---|
| **xanh lá** | thông dải BP, 300–4000 Hz | **mặc định khi bật**, giống bản trước |
| xanh dương | thông cao HP, > 300 Hz | |
| trắng | tắt FIR | |
| đỏ | thông thấp LP, < 4000 Hz | |

Mỗi lần bấm S2 đi tiếp một bước theo thứ tự trên. Đổi bộ lọc thì mạch xóa trạng thái và học lại mức ồn,
nên đừng nói ngay sau khi bấm. Nút **S1** là reset.

---

## 2. Cấu trúc thư mục

```
Group8_FIR_AI_COM6/
├── BAN_GIAO_2026_11_10.md     file này
├── 1_CAI_DAT.bat              cài Python + thư viện cho AI (1 lần)
├── 2_THU_AM.bat               web thu âm bằng mic laptop
├── 3_TRAIN.bat                train lại 2 bản mô hình
├── 4_BUILD_FPGA.bat           xuất mô hình sang Verilog + build bitstream bằng Gowin
├── 5_MO_PHONG.bat             mô phỏng kiểm chứng (cần Icarus Verilog)
├── FPGA/
│   ├── src/                   toàn bộ Verilog dùng để build (danh sách ở mục 9)
│   ├── firmware/              voice.S (firmware RISC-V), asm.py (trình dịch), voice.hex
│   ├── rom/                   trọng số mô hình, ROM mel/log, hệ số FIR 3 bank, twiddle FFT
│   ├── sim/                   testbench: tb_soc.v (CPU + nút + đèn), tb_voice_pipeline.v (FIR + AI)
│   └── bitstream/group8_fir_ai.fs   bitstream đã build sẵn (mô hình "user")
└── AI/
    ├── kws_common.py          chuỗi xử lý đúng từng bit như FPGA, suy luận int8
    ├── kws_stream.py          mô hình tham chiếu của luồng chạy liên tục trên FPGA
    ├── 1_preprocess.py … 7_fir_noise_test.py  các bước (mục 7)
    ├── ai_engine.py           nhận diện 1 file WAV trên máy tính
    ├── export/google/, export/user/   2 bản mô hình đã train
    ├── recordings/            84 bản thu có nhãn, mic laptop (web thu âm ghi vào đây)
    ├── recordings_fpga/       216 bản thu mic INMP441 (7 bản có nhãn), dùng làm nhiễu nền thật
    ├── hw_rom/                ROM Hamming/twiddle/FIR của nhóm + vector kiểm chứng
    └── data/hw_noise.npz      nhiễu nền cắt từ bản thu mic INMP441
```

Dataset Google Speech Commands (2,3 GB) **không** nằm trong gói; `3_TRAIN.bat` tự tải lần đầu.

---

## 3. Kiến trúc phần cứng

```
                    ┌──────────────────────── tang20k_top ─────────────────────────┐
  nút S1 (reset) ──►│ reset                                                        │
  nút S2 ─────────► │ KEY[0] ──┐                                                   │
                    │          ▼            soc_top                                │
                    │   ┌────────────┐   ┌─────────┐   ┌──────────────┐            │
                    │   │ RISC-V     │◄─►│ soc_bus │◄─►│ Instr/Data   │            │
                    │   │ RV32I      │   └────┬────┘   │ RAM, GPIO    │            │
                    │   │ (firmware  │        │        └──────────────┘            │
                    │   │  voice.S)  │        ▼                                    │
                    │   └────────────┘   ┌──────────────────────────────────┐      │
  INMP441 ◄─SCK,WS──┤                    │ voice_mmio  (0x3000_00xx)        │      │
          ──SD─────►│                    │  audio_frontend → voice_pipeline │      │
                    │                    │                  (FIR → AI)      │──────┼──► đèn RGB (WS2812)
                    │                    └───────────────┬──────────────────┘      │
                    │                                    ▼ mã lệnh do CPU ghi       │
                    │                         voice_led_controller ────────────────┼──► 6 đèn
                    └──────────────────────────────────────────────────────────────┘
```

**Vai trò của CPU** (firmware `FPGA/firmware/voice.S`, khoảng 30 lệnh, chú thích từng dòng). CPU lặp mãi hai việc:

1. Đọc nút S2 (có chống rung). Mỗi lần bấm: ghi bộ lọc mới vào `VOICE_CTRL`, ghi màu tương ứng vào `VOICE_RGB`.
2. Khi khối AI báo có kết quả: đọc mã lệnh từ `VOICE_STATUS`, ghi sang `VOICE_LED` (6 đèn), ghi `VOICE_ACK` để xóa cờ.

**Thanh ghi của khối giọng nói** (`voice_mmio.v`):

| Địa chỉ | Tên | | Ý nghĩa |
|---|---|---|---|
| 0x3000_0000 | VOICE_CTRL | R/W | [1:0] bộ lọc: 0 tắt, 1 LP, 2 BP, 3 HP |
| 0x3000_0004 | VOICE_STATUS | R | [0] có kết quả mới, [1] đang nghe thấy tiếng, [7:4] mã lệnh 0..8 |
| 0x3000_0008 | VOICE_ACK | W | xóa cờ "có kết quả mới" |
| 0x3000_000C | VOICE_LED | W | [3:0] mã lệnh → voice_led_controller |
| 0x3000_0010 | VOICE_RGB | R/W | [23:0] màu đèn RGB 0xRRGGBB |

Các địa chỉ cũ vẫn giữ: GPIO 0x1000_0000/04, SEG 0x1000_0008, SW 0x1000_000C, KEY 0x1000_0020.

**Firmware** viết bằng hợp ngữ RV32I, dịch bằng `python FPGA/firmware/asm.py voice.S voice.hex`
(`4_BUILD_FPGA.bat` tự làm bước này).

**Tài nguyên** (Gowin, GW2AR-18C):

| | Dùng | |
|---|---|---|
| Logic (LUT+ALU) | 8 988 / 20 736 | 44% |
| Thanh ghi | 2 682 / 15 750 | 18% |
| BSRAM | 34 / 46 | 74% |
| DSP | 11,25 / 24 | 47% |
| Fmax | 35,9 MHz (cần 27 MHz), 0 vi phạm timing | |

---

## 4. Luồng xử lý tín hiệu

Tất cả chạy liên tục trên FPGA, không cần nút bấm để thu.

```
INMP441 ─I2S─► i2s_rx ─► dc_removal ─► normalization (gain ×8)           [audio_frontend, của nhóm]
   16 kHz, 24 bit         lọc DC ~10 Hz    → PCM 16 bit
        │
        ▼
   fir_accelerator 63 tap, bank LP/BP/HP hoặc bỏ qua (nút S2)             [của nhóm]
        │
        ├──────────────────────────────┐
        ▼                              ▼
   kws_features (mỗi 10 ms)        kws_trigger (mỗi 10 ms)
   400 mẫu gần nhất                năng lượng của x[n]−x[n−1] trên 160 mẫu
   → windowing (Hamming) [nhóm]    → cộng trượt 0,3 s
   → fft_accelerator 512  [nhóm]   → so với nền ồn ×16 (12 dB)
   → |X|² → 20 dải mel             → chờ đỉnh năng lượng không tăng thêm 0,4 s
   → cộng 2 khung (20 ms)          → chọn đoạn 1 giây quanh đỉnh
   → log2 → vòng đệm 1,28 s              │
        │                                 │
        └──────────────┬──────────────────┘
                       ▼
   kws_core: lấy 49 khung × 20 dải của đoạn đã chọn, trừ giá trị lớn nhất, kẹp 0..127
                       ▼
   kws_cnn: CNN int8, 1 bộ nhân-cộng, ~7 ms  → 9 điểm số → chọn lớp + ngưỡng → mã lệnh 0..8
                       ▼
   CPU đọc → voice_led_controller → 6 đèn
```

Giải thích từng bước, theo góc nhìn điện tử:

| Bước | Làm gì | Vì sao |
|---|---|---|
| FIR | Lọc theo bank đang chọn | Bỏ phần phổ chứa nhiễu (mục 6) |
| Khung 25 ms, bước 10 ms + Hamming | Giọng nói coi như không đổi trong 25 ms; cửa sổ làm 2 đầu khung về gần 0 | FFT không bị rò phổ |
| FFT 512 → `re² + im²` | Năng lượng 257 bin tần số | |
| 20 dải mel, 200–7500 Hz | Gộp bin theo thang tai người (dải thấp hẹp, dải cao rộng). Mỗi bin góp vào tối đa 2 dải với trọng số `u` và `256−u` lấy từ ROM | Giảm số lượng số; bỏ hẳn vùng dưới 200 Hz vì mic thật nhiều tiếng ù ở đó |
| Cộng 2 khung | 98 khung → 49 khung 20 ms | Mạng nhỏ đi một nửa |
| log2 số nguyên | `16·e + LUT[m]`: `e` = vị trí bit 1 cao nhất, `m` = 5 bit kế tiếp, LUT 32 dòng | Không cần mạch tính log; âm to/nhỏ chỉ còn là cộng/trừ một hằng số |
| Trừ max, kẹp | `q = clip((L − Lmax + 256) >> 1, 0, 127)` | Nói to hay nhỏ, gain khác nhau đều cho cùng đặc trưng; nền dưới đỉnh 48 dB về cùng mức sàn |
| Bộ kích hoạt | Năng lượng của hiệu `x[n]−x[n−1]` (bỏ ù tần số thấp). Nền ồn giảm ngay khi môi trường yên hơn, tăng chậm (1/128 mỗi 10 ms) khi ồn hơn | Tự chỉnh theo phòng; không cần nút bấm để thu |
| Sau mỗi lần nhận diện | Nghỉ 0,3 s rồi chờ hết tiếng mới nghe tiếp | Không nhận một từ hai lần |

Độ trễ: khoảng 0,4–0,5 giây sau khi nói xong.

---

## 5. Mô hình AI

### Kiến trúc: CNN 1 chiều trượt theo thời gian

```
49 khung × 20 dải ─► conv 5 khung, 20→24 kênh, bước 2 ─► 23 × 24
                  ─► conv 3 khung, 24→32 kênh, bước 2 ─► 11 × 32
                  ─► conv 3 khung, 32→48 kênh          ─►  9 × 48
                  ─► conv 3 khung, 48→64 kênh          ─►  7 × 64
                  ─► max theo thời gian                ─► 64
                  ─► fc                                ─► 9 điểm số: zero..six, unknown, silence
```

- **Kích thước:** 19 104 trọng số int8 + 177 bias int32 ≈ 19 KB.
- **Tính toán:** 187 104 phép nhân-cộng ≈ 6,9 ms với 1 bộ MAC ở 27 MHz.
- **Vì sao dùng CNN 1 chiều:** mạng trượt một cửa sổ nhỏ dọc thời gian rồi lấy max, nên từ nói sớm hay muộn trong
  đoạn 1 giây vẫn nhận ra, với số trọng số nhỏ.

### Tối ưu cho phần cứng

- **Mô phỏng đúng từng bit:** lúc train, Python tính Hamming/FFT/FIR y hệt mạch của nhóm. Đã đối chiếu với vector
  kiểm chứng của nhóm: 2 048 bin FFT và 1 120 mẫu FIR, sai lệch 0. Mô hình học đúng thứ mạch tạo ra.
- **Chỉ số nguyên:** trọng số int8, bias int32. Mọi hệ số tỉ lệ là lũy thừa của 2, nên chỉ cần phép dịch, không cần
  bộ chia hay số thực.
- **Gộp BatchNorm:** BatchNorm và phép chuẩn hóa đầu vào được gộp hẳn vào trọng số; mạch không phải làm thêm gì.
- **QAT (train có lượng tử hóa):** khi train, trọng số và đầu ra từng lớp được làm tròn đúng như phần cứng. Suy luận
  int8 trùng 100% với lúc train.
- **Một bộ nhân-cộng:** bộ đệm lưu "khung trước, kênh sau", nên mỗi nơ-ron đọc `K×C` byte liên tiếp. Cả mạng chỉ
  cần 1 bộ MAC, 1 bộ đếm địa chỉ và 1 bộ dịch bit; mỗi lớp conv chính là một lớp nhân-cộng chạy lặp.
- **Quyết định không cần softmax:** chỉ nhận lệnh khi điểm cao nhất hơn điểm thứ hai ít nhất `margin`. Ngưỡng này
  chọn trên tập val sao cho hành động sai ≤ 1%; dưới ngưỡng thì ra UNKNOWN và đèn không đổi.

### Kỹ thuật train

- **Dữ liệu:** Google Speech Commands v0.02, 9 lớp, âm **không qua FIR** (FIR chỉ dùng lúc chạy trên mạch). Lớp `unknown` lấy từ các từ khác, nhiều gấp 3 lần một lớp lệnh
  để đèn ít bật nhầm.
- **Tăng cường cho giống mạch thật:**
  - nhiễu nền cắt từ chính mic INMP441;
  - lệch DC, cắt đỉnh, tiếng vọng phòng;
  - đổi tốc độ/cao độ ±15%, dịch thời gian.
- **SpecAugment:** che ngẫu nhiên vài khung hoặc vài dải tần, để mạng không dựa vào một chi tiết duy nhất (ví dụ âm
  "ks" cuối của "six").
- **Hai bản mô hình:**

| Bản | Dữ liệu | Test sạch | Có nhiễu SNR 5–15 dB | Giọng Việt, 18 bản giữ riêng |
|---|---|---|---|---|
| `google` | chỉ Google | 94,6% | 91,9% | 13/18 |
| `user` (trong bitstream) | + 91 bản thu có nhãn, mỗi bản ×40 tăng cường | 95,2% | 92,0% | **17/18** |

18 bản giữ riêng thu cùng người, cùng buổi với các bản dùng để train, nên con số 17/18 lạc quan. Thử thật
nhất là để một người chưa từng thu nói vào mạch.

---

## 6. Bộ lọc FIR có giúp gì không?

Đo bằng `7_fir_noise_test.py`: tập test (người mô hình chưa từng nghe) trộn từng loại nhiễu, rồi cho đi qua từng
bank FIR, tính đúng từng bit như mạch. Mô hình `google`, 1 200 mẫu:

| Điều kiện | Không lọc | LP | BP | HP |
|---|---|---|---|---|
| Sạch | 94,7% | 91,8% | 91,7% | 94,8% |
| Ù điện lưới 50/60 Hz + rung, SNR 10 dB | 94,1% | 89,3% | 90,6% | 94,2% |
| … SNR 5 dB | 93,3% | 88,3% | 90,2% | **94,1%** |
| … SNR 0 dB | 90,9% | 83,8% | 88,8% | **93,6%** |
| Xì cao tần > 4 kHz, SNR 10 dB | 91,7% | 91,6% | 90,6% | 91,9% |
| … SNR 5 dB | 90,7% | 91,2% | 90,8% | 89,1% |
| … SNR 0 dB | 87,2% | **90,4%** | 89,8% | 87,2% |
| Nhiễu trắng, SNR 10 dB | 93,7% | 88,5% | 89,1% | 93,1% |

Kết luận:

- **FIR giúp khi bank khớp loại nhiễu.** HP giữ được 93,6% khi có tiếng ù mạnh (không lọc: 90,9%). LP giữ được
  90,4% khi có tiếng xì mạnh (không lọc: 87,2%).
- **Khi không có loại nhiễu đó, lọc làm kém đi.** LP và BP cắt mất âm gió s/z/th trên 4 kHz mà mô hình dùng để
  phân biệt six/zero/two/three, nên ở âm sạch kém khoảng 3%.
- **Đó là lý do có nút chọn bộ lọc:** chọn theo môi trường. Phòng có quạt hoặc điện ù thì dùng HP; nhiều tiếng xì
  thì dùng LP; yên tĩnh thì tắt lọc hoặc dùng HP.
- **Mặc định vẫn là BP** để giữ hành vi của bản trước. Nếu nhóm muốn kết quả tốt nhất nói chung, nên đổi mặc định
  sang HP: sửa `mode <= 2'd2` trong `voice_mmio.v` và `addi s2, zero, 2` trong `voice.S` thành 3.

---

## 7. Thu âm, train lại, build lại

### Cài đặt (1 lần)

- **Python 3.10 trở lên** (python.org), rồi bấm đúp `1_CAI_DAT.bat`.
- **Gowin EDA** (bản Education miễn phí), cài vào `C:\Gowin\...`. Nếu cài chỗ khác thì đặt biến môi trường
  `GOWIN_SH` trỏ tới `gw_sh.exe`.
- **Icarus Verilog** (không bắt buộc, chỉ để mô phỏng): `choco install iverilog -y` trong PowerShell chạy quyền Administrator.

### Thu âm: `2_THU_AM.bat`

Trang http://localhost:5000 thu 2 giây bằng mic laptop.

1. Chọn trước từ sẽ nói ở hàng nút trên cùng, rồi bấm thu và nói ngay.
2. Mỗi người: mỗi từ 8–10 lần. Thêm vài lần "từ khác" (seven, hello, tên người…) và "im lặng".
3. Đổi khoảng cách, tốc độ, độ to giữa các lần.
4. Nói sai từ thì bấm vào từ thật sự đã nói ở hàng nút bên dưới để sửa nhãn.

Bản thu lưu ở `AI\recordings\` (`<id>_raw.wav` + nhãn trong `log.jsonl`). Trang cũng hiện ngay mô hình đoán gì.
Khoảng 1/3 số bản tự động được **giữ riêng để test**, không bao giờ đem train.

Thu bằng mic laptop là đủ để mô hình học cách phát âm của người nói, vì lỗi chính nằm ở giọng chứ không ở mic.

### Train: `3_TRAIN.bat`

- Lần đầu tải dataset và tính đặc trưng: khoảng 30–40 phút.
- Sau đó mỗi lần train: khoảng 30 phút cho cả 2 bản (CPU, không cần GPU).
- Kết quả ghi ở `AI\export\user\ket_qua_test.txt`. Xem dòng **"phần giữ riêng để test"**: đó là độ chính xác trên
  các bản thu mô hình chưa từng thấy.

### Build: `4_BUILD_FPGA.bat`

Chọn `user` hoặc `google`. Script sẽ:
- xuất trọng số vào `FPGA\rom\`, sinh `FPGA\src\kws_params.vh` và `soc_paths.vh` (đường dẫn theo nơi đặt thư mục);
- dịch firmware;
- chạy Gowin và ghi đè `FPGA\bitstream\group8_fir_ai.fs`.

Mất khoảng 3 phút. Script **không** tự nạp mạch.

Chuyển thư mục sang máy hoặc ổ khác thì chạy lại `4_BUILD_FPGA.bat` một lần để cập nhật đường dẫn.

### Mô phỏng: `5_MO_PHONG.bat` (khoảng 30 phút)

1. **SoC + firmware thật:** khởi động ở BP/xanh lá; bấm S2 đổi đủ vòng màu; giải mã tín hiệu chân đèn RGB;
   AI báo "five" → CPU → 5 đèn sáng; CPU xóa cờ.
2. **FIR + AI với âm thanh thật:** so từng điểm số với mô hình Python `kws_stream.py`.

Nếu muốn dùng giao diện Gowin: tạo project mới với thiết bị GW2AR-LV18QN88C8/I7 (version C), thêm mọi file
trong `FPGA\src\`, top module `tang20k_top`, include path `FPGA\src`. Danh sách lệnh đầy đủ có trong
`FPGA\build.tcl` (sinh ra sau lần build đầu).

### Các bước Python bên trong

| Script | Làm gì |
|---|---|
| `kws_common.py` | Cấu hình; mô hình đúng từng bit của FIR/Hamming/FFT; mel, log2 số nguyên; suy luận int8; luật quyết định |
| `1_preprocess.py` | Tải dataset, tăng cường dữ liệu, tính đặc trưng → `features/` |
| `2_train_export.py` | Train float → gộp BatchNorm → QAT → xuất int8 → `export/google` (thêm `--user-copies 40` → `export/user`) |
| `3_test.py` | Đo độ chính xác, chọn ngưỡng margin, chạy lại trên các bản thu có nhãn |
| `4_web_demo.py` | Web thu âm / thử nhận diện bằng mic laptop |
| `6_export_fpga.py` | Mô hình → ROM/Verilog, dịch firmware, mô phỏng (`--sim`), build (`--build`) |
| `7_fir_noise_test.py` | Bảng FIR × nhiễu ở mục 6 |
| `kws_stream.py` | Mô hình tham chiếu của luồng chạy liên tục (bộ kích hoạt + vòng đệm) mà RTL phải khớp từng bit |

---

## 8. Đã kiểm chứng / chưa kiểm chứng

**Đã kiểm chứng:**

- Mô hình Python của FIR, Hamming, FFT khớp từng bit với vector kiểm chứng của nhóm.
- Khối AI (đặc trưng, bộ kích hoạt, CNN) khớp từng bit với Python khi mô phỏng 12 giây âm thanh: 5/5 lần nhận diện
  trùng vị trí đoạn, mức âm, 9 điểm số và mã lệnh.
- Mô phỏng SoC với CPU chạy firmware thật: đạt cả 10 bước kiểm tra (nút S2 đổi đủ 4 bộ lọc, đúng 4 màu, tín hiệu
  chân WS2812 đúng, AI → CPU → 6 đèn, CPU xóa cờ).
- Gowin build không lỗi, không vi phạm timing.

**Chưa kiểm chứng:**

- **Bản trong gói này chưa có ai chạy trên mạch thật.**
- **Chân nút S2 (87) và đèn RGB (79)** lấy theo sơ đồ chung của Tang Nano 20K; bản trước của nhóm chưa dùng hai chân
  này. Nếu nút hoặc đèn RGB không phản ứng, kiểm tra hai chân này trong `FPGA\src\tang20k.cst` trước tiên.
- Mô phỏng FIR + AI qua `voice_pipeline.v` (đã thêm FIR) chưa chạy lần nào. Phần AI phía sau đã khớp từng bit, và
  FIR là khối có sẵn của nhóm, nhưng chỗ nối hai khối chưa được mô phỏng. Chạy `5_MO_PHONG.bat` để kiểm.

---

## 9. Thay đổi so với bản trước của nhóm

**Giữ nguyên, không sửa dòng nào:**
- CPU và các khối lõi: `rv32i_cpu` và 14 module con, `Instr_Memory`, `Data_RAM`, `GPIO`, `Hex7_Seg`, `Seg7_Decoder`.
- Thu âm: `audio_frontend`, `i2s_rx`, `dc_removal`, `normalization`.
- FIR: `fir_accelerator`, `fir_controller`, `fir_coeff_rom`.
- FFT: `windowing`, `hamming_rom`, `fft_accelerator`, `fft_controller`, `butterfly`, `twiddle_rom`.
- Đèn: `voice_led_controller`.

**Đã sửa:**

| File | Thay đổi |
|---|---|
| `soc_top.v` | Bỏ UART, luồng thu liên tục, cầu batch DSP, accel_stub. Thêm `voice_mmio`. CPU ghi mã lệnh cho đèn (trước kia nhận từ UART). Thêm cổng `rgb_led` |
| `soc_bus.v` | Bỏ chờ UART đầy. Danh sách địa chỉ hợp lệ: bỏ UART/DSP cũ, thêm 5 thanh ghi `VOICE_*` |
| `tang20k_top.v` | Bỏ chân UART. Thêm nút S2 (đồng bộ 2 flip-flop) vào `KEY[0]` và chân đèn RGB |
| `tang20k.cst` / `tang20k.sdc` | Bỏ chân 69/70 (UART). Thêm S2 = chân 87, RGB = chân 79 |

**Thêm mới:**

| File | Làm gì |
|---|---|
| `voice_mmio.v` | Thanh ghi cho CPU; nối mic → `voice_pipeline`; đèn RGB |
| `voice_pipeline.v` | FIR của nhóm (hoặc bỏ qua) → AI; xóa trạng thái khi đổi bộ lọc |
| `kws_core.v` | Ghép đặc trưng + kích hoạt + chuẩn hóa + CNN |
| `kws_features.v` | Khung, Hamming, FFT (khối của nhóm), mel, log2, vòng đệm |
| `kws_trigger.v` | Phát hiện tiếng nói, chọn đoạn 1 giây |
| `kws_cnn.v` | CNN int8, 1 bộ nhân-cộng, chọn lớp + ngưỡng |
| `kws_ram.v` | RAM 1 cổng ghi + 1 cổng đọc (để Gowin đặt vào BSRAM) |
| `ws2812.v` | Điều khiển đèn RGB WS2812 |
| `kws_params.vh`, `soc_paths.vh` | Sinh tự động (tham số mạng, đường dẫn ROM) |
| `firmware/voice.S`, `asm.py` | Firmware mới (thay `mic_live.c`) và trình dịch |

**Bỏ:** `UART.v`, `UART_Rx.v`, `UART_Tx.v`, `Baud_Gen.v`, `FIFO.v`, `audio_live_stream.v`, `offline_audio_bridge.v`,
`dsp_batch_top.v`, `dsp_batch_accelerator.v`, `clip_block_ram.v`, `accel_stub.v`, firmware `mic_live.c`,
web `Tang_Mic_Web` (thu âm/nhận diện qua UART).

Luồng batch cũ (lọc cả đoạn 1 giây trong RAM rồi mới FFT) được thay bằng luồng liên tục: FIR lọc từng mẫu ngay khi
mic gửi tới, FFT chạy mỗi 10 ms. Thuật toán FIR/Hamming/FFT không đổi, chỉ đổi cách cấp dữ liệu.
