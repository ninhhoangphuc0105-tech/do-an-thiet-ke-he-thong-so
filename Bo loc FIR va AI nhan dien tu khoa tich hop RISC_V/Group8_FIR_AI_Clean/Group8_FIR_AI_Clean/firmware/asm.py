"""
Trình dịch hợp ngữ RV32I rất nhỏ, chỉ đủ cho voice.S (không cần cài GCC cho RISC-V).

Hỗ trợ: lui, addi, andi, slli, srli, lw, sw, beq, bne, jal, jalr, .word, nhãn, chú thích '#',
và %lo(nhãn) = địa chỉ của nhãn (phải < 2048).
Kết quả: file hex 1024 dòng (mỗi dòng 1 lệnh 32 bit), nạp cho cả Instr_Memory và Data_RAM như bản của nhóm.

Chạy:  python asm.py voice.S voice.hex
"""
import re
import sys

REG = {f"x{i}": i for i in range(32)}
REG.update(zero=0, ra=1, sp=2, gp=3, tp=4, t0=5, t1=6, t2=7, s0=8, fp=8, s1=9,
           **{f"a{i}": 10 + i for i in range(8)}, **{f"s{i}": 16 + i for i in range(2, 12)},
           **{f"t{i}": 25 + i for i in range(3, 7)})
ITYPE = {"addi": (0x13, 0), "andi": (0x13, 7), "slli": (0x13, 1), "srli": (0x13, 5),
         "lw": (0x03, 2), "jalr": (0x67, 0)}


def r(name):
    return REG[name.strip()]


def imm_of(tok, labels):
    tok = tok.strip()
    m = re.fullmatch(r"%lo\((\w+)\)", tok)
    if m:
        v = labels[m.group(1)]
        assert v < 2048, "%lo chỉ dùng cho nhãn < 2048"
        return v
    return int(tok, 0)


def encode(op, args, pc, labels):
    if op == "lui":
        return (imm_of(args[1], labels) << 12) | (r(args[0]) << 7) | 0x37
    if op in ("lw", "jalr") and "(" in args[-1]:
        m = re.fullmatch(r"(.*)\((\w+)\)", args[-1].strip())
        args = [args[0], m.group(2), m.group(1)]
    if op in ITYPE:
        opc, f3 = ITYPE[op]
        imm = imm_of(args[2], labels)
        assert -2048 <= imm < 2048
        return ((imm & 0xFFF) << 20) | (r(args[1]) << 15) | (f3 << 12) | (r(args[0]) << 7) | opc
    if op == "sw":
        m = re.fullmatch(r"(.*)\((\w+)\)", args[1].strip())
        imm, rs1, rs2 = int(m.group(1), 0), r(m.group(2)), r(args[0])
        return (((imm >> 5) & 0x7F) << 25) | (rs2 << 20) | (rs1 << 15) | (2 << 12) | ((imm & 0x1F) << 7) | 0x23
    if op in ("beq", "bne"):
        off = labels[args[2].strip()] - pc
        f3 = 0 if op == "beq" else 1
        return ((((off >> 12) & 1) << 31) | (((off >> 5) & 0x3F) << 25) | (r(args[1]) << 20) | (r(args[0]) << 15) |
                (f3 << 12) | (((off >> 1) & 0xF) << 8) | (((off >> 11) & 1) << 7) | 0x63)
    if op == "jal":
        off = labels[args[1].strip()] - pc
        return ((((off >> 20) & 1) << 31) | (((off >> 1) & 0x3FF) << 21) | (((off >> 11) & 1) << 20) |
                (((off >> 12) & 0xFF) << 12) | (r(args[0]) << 7) | 0x6F)
    raise SystemExit(f"Lệnh không hỗ trợ: {op}")


def assemble(text):
    lines = []
    for raw in text.splitlines():
        line = raw.split("#")[0].strip()
        while ":" in line:                               # nhãn
            name, line = line.split(":", 1)
            lines.append(("label", name.strip()))
            line = line.strip()
        if line:
            op, _, rest = line.partition(" ")
            lines.append((op, [a for a in rest.split(",")] if rest.strip() else []))
    labels, pc = {}, 0
    for op, a in lines:                                  # lượt 1: địa chỉ nhãn
        if op == "label":
            labels[a] = pc
        else:
            pc += 4
    words, pc = [], 0
    for op, a in lines:                                  # lượt 2: mã máy
        if op == "label":
            continue
        words.append(int(a[0], 0) & 0xFFFFFFFF if op == ".word" else encode(op, a, pc, labels))
        pc += 4
    return words


def main():
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    src, out = sys.argv[1], sys.argv[2]
    words = assemble(open(src, encoding="utf-8").read())
    assert len(words) <= 512, "firmware quá dài"
    words += [0x00000013] * (1024 - len(words))         # phần còn lại: lệnh nop
    open(out, "w").write("".join(f"{w:08x}\n" for w in words))
    print(f"{src} -> {out}: {sum(1 for w in words if w != 0x13)} từ lệnh/dữ liệu")


if __name__ == "__main__":
    main()
