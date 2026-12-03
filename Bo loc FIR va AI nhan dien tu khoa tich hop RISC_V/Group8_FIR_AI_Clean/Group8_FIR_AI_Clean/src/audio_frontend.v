// ============================================================================
// audio_frontend.v  -  Khoi thu am: mic I2S -> PCM da lam sach, giao dien valid/ready
// ----------------------------------------------------------------------------
// Do an TKHTS nhom 8 - Khoi thu am va tien xu ly
//
//   mic INMP441 --I2S--> i2s_rx --24b--> dc_removal --24b-->
//                normalization --16b Q1.15 (valid/ready)--> [FIR]
//
// * fs = FS_HZ chinh xac (bo chia phan so trong i2s_rx), mac dinh 16000 Hz.
// * Dau ra: signed 16 bit Q1.15, 1 mau moi 1/fs. out_valid giu muc 1 den khi
//   out_ready = 1 (bat tay AXI-Stream).
// * KHONG dung FIFO: moi tang (dc_removal, normalization) giu 1 mau trong thanh
//   ghi. Phia sau (FIR) phai nhan mau trong vong 1 chu ky mau (62.5 us = 1687
//   chu ky clk); FIR can ~1000 chu ky/mau nen du thoi gian. Neu den luc co mau
//   moi ma tang dau van chua nhan duoc -> bo mau moi, bat co sample_drop.
// * Reset: rst_n muc thap, dong bo voi clk, giu toi thieu 2 chu ky.
// * Do tre tu luc mic gui xong bit cuoi den out_valid: ~6 chu ky clk.
// ============================================================================
module audio_frontend #(
    parameter CLK_HZ  = 27000000,
    parameter FS_HZ   = 16000
)(
    input  wire               clk,
    input  wire               rst_n,

    // ---- dieu khien (tu RISC-V / switch) ----
    input  wire               en,          // 1 = thu am
    input  wire               ch_sel,      // 0 = kenh trai (L/R mic noi GND)
    input  wire [3:0]         gain_shift,  // gain = 2^gain_shift (0..15, +6 dB/buoc)
    input  wire               dc_bypass,   // 1 = bo qua loc DC
    input  wire               clr_flags,   // xoa cac co dinh

    // ---- chan noi mic INMP441 ----
    output wire               i2s_sck,
    output wire               i2s_ws,
    input  wire               i2s_sd,

    // ---- dau ra PCM (toi FIR) ----
    output wire               out_valid,
    input  wire               out_ready,
    output wire signed [15:0] out_data,

    // ---- trang thai ----
    output reg                sample_drop,     // co dinh: mat mau vi FIR nhan qua cham
    output wire               clip_sticky,     // co dinh: da co mau bi bao hoa
    output wire               clip             // xung: mau hien tai bi bao hoa
);

    // ---------------- I2S ----------------
    wire               pcm_valid;
    wire signed [23:0] pcm_raw;

    i2s_rx #(.CLK_HZ(CLK_HZ), .FS_HZ(FS_HZ), .DATA_BITS(24)) u_i2s (
        .clk(clk), .rst_n(rst_n), .en(en), .ch_sel(ch_sel),
        .i2s_sck(i2s_sck), .i2s_ws(i2s_ws), .i2s_sd(i2s_sd),
        .pcm_valid(pcm_valid), .pcm_raw(pcm_raw), .pcm_data()
    );

    // ---------------- Khong FIFO: i2s_rx -> dc_removal truc tiep ----------------
    wire dc_in_ready;

    // co mau moi tu mic nhung dc_removal chua nhan duoc (tang sau dang day) -> mat mau
    always @(posedge clk) begin
        if (!rst_n || clr_flags)       sample_drop <= 1'b0;
        else if (pcm_valid && !dc_in_ready) sample_drop <= 1'b1;
    end

    // ---------------- DC removal (24 bit) ----------------
    wire               dc_valid, n_in_ready;
    wire signed [23:0] dc_data;

    dc_removal #(.DATA_W(24), .K(8), .FRAC(8)) u_dc (
        .clk(clk), .rst_n(rst_n), .bypass(dc_bypass),
        .in_valid(pcm_valid), .in_ready(dc_in_ready), .in_data(pcm_raw),
        .out_valid(dc_valid), .out_ready(n_in_ready), .out_data(dc_data)
    );

    // ---------------- Normalization 24 -> 16 ----------------
    normalization #(.IN_W(24), .OUT_W(16)) u_norm (
        .clk(clk), .rst_n(rst_n), .gain_shift(gain_shift), .clr_clip(clr_flags),
        .in_valid(dc_valid), .in_ready(n_in_ready), .in_data(dc_data),
        .out_valid(out_valid), .out_ready(out_ready), .out_data(out_data),
        .clip(clip), .clip_sticky(clip_sticky)
    );

endmodule
