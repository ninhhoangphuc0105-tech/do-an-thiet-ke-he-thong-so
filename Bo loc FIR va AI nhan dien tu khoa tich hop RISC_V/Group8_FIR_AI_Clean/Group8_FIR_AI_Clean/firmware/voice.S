# ============================================================================
# voice.S - Firmware RISC-V (RV32I) cho SoC nhan dien lenh giong noi
# ----------------------------------------------------------------------------
# CPU lam 2 viec, lap mai mai:
#   1. Nut S2: moi lan bam doi bo loc FIR  tat -> LP -> BP -> HP -> tat ...  va doi mau den RGB.
#   2. Khi khoi AI bao co ket qua: doc ma lenh 0..8, gui sang 6 den, xoa co.
# Dich bang:  python asm.py voice.S voice.hex   (chi dung cac lenh RV32I co ban)
#
# Thanh ghi dung xuyen suot:
#   s0 = 0x3000_0000  khoi giong noi (VOICE_*)       s1 = 0x1000_0000  GPIO / KEY
#   s2 = bo loc hien tai (0..3)                      s3 = trang thai nut lan doc truoc
# ============================================================================

_start:
        lui   sp, 1                 # sp = 0x1000 (dinh RAM 4 KB)
        lui   s0, 0x30000           # s0 = 0x3000_0000
        lui   s1, 0x10000           # s1 = 0x1000_0000
        addi  s2, zero, 2           # bat dau voi BP, giong mac dinh cua nhom
        jal   ra, set_filter
        addi  s3, zero, 0           # nut chua bam

loop:
        # ---------- 1. nut S2 ----------
        lw    t0, 0x20(s1)          # doc KEY (0x1000_0020)
        andi  t0, t0, 1             # bit0 = S2
        beq   t0, s3, check_ai      # khong doi trang thai -> bo qua
        addi  s3, t0, 0             # nho trang thai moi
        beq   t0, zero, debounce    # vua NHA nut: chi cho het rung
        addi  s2, s2, 1             # vua BAM nut: bo loc tiep theo
        andi  s2, s2, 3
        jal   ra, set_filter
debounce:
        lui   t1, 0x40              # cho khoang 20 ms cho tiep diem het rung (0x40000 vong)
wait:
        addi  t1, t1, -1
        bne   t1, zero, wait

        # ---------- 2. ket qua AI ----------
check_ai:
        lw    t0, 4(s0)             # VOICE_STATUS
        andi  t1, t0, 1             # bit0 = co ket qua moi
        beq   t1, zero, loop
        srli  t1, t0, 4
        andi  t1, t1, 15            # ma lenh 0..8
        sw    t1, 0x0C(s0)          # VOICE_LED -> 6 den
        sw    zero, 8(s0)           # VOICE_ACK: xoa co
        jal   zero, loop

# ---------- dat bo loc s2 va mau den RGB tuong ung ----------
set_filter:
        sw    s2, 0(s0)             # VOICE_CTRL = bo loc
        slli  t0, s2, 2             # t0 = s2 * 4
        addi  t0, t0, %lo(colors)   # dia chi colors[s2] (bang mau nam o dau RAM, < 2 KB)
        lw    t0, 0(t0)
        sw    t0, 0x10(s0)          # VOICE_RGB
        jalr  zero, 0(ra)

# Mau den (0xRRGGBB, de do sang thap cho do choi mat):
colors:
        .word 0x101010              # 0: tat bo loc   -> trang
        .word 0x200000              # 1: thong thap   -> do
        .word 0x002000              # 2: thong dai    -> xanh la
        .word 0x000020              # 3: thong cao    -> xanh duong
