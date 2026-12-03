// ============================================================================
// kws_features.v - Dac trung log-mel chay lien tuc (dung nhu kws_common.compute_features)
// ----------------------------------------------------------------------------
//   Moi khi du 160 mau moi (sau 400 mau dau): 400 mau gan nhat
//   -> windowing.v (Hamming Q1.15, khoi cua nhom) -> fft_accelerator.v (FFT 512, khoi cua nhom, 257 bin)
//   -> P = re^2 + im^2 -> 20 dai mel: dai seg += u*P, dai seg-1 += (256-u)*P   (ROM mel_seg/mel_u)
//   -> cong 2 khung lien nhau -> log2 Q4 (do bit 1 cao nhat + bang 32 dong)
//   -> ghi vong dem 64 khung x 32 o (dung 20), dia chi {khung[5:0], dai[4:0]}
//
// Khung (FFT) thu f phu mau [160f, 160f+400) tinh tu mau dau tien sau reset.
// Khung log-mel thu m = tong cua khung FFT 2m va 2m+1; xong o mau 320m+560.
// Moi khung FFT mat ~12.5k chu ky, trong khi 160 mau = 270k chu ky o 27 MHz.
// ============================================================================
`timescale 1ns/1ps
`default_nettype none
module kws_features (
    input  wire               clk,
    input  wire               rst,
    input  wire               s_valid,
    input  wire signed [15:0] s_data,
    // doc vong dem log-mel (tre 1 chu ky)
    input  wire [10:0]        rd_addr,
    output reg  [9:0]         rd_data,
    output reg  [15:0]        m_count       // so khung log-mel da ghi xong
);
`include "kws_params.vh"

    // ---------------- vong dem am thanh 512 mau ----------------
    reg signed [15:0] aring [0:511];
    reg [8:0]  wp;
    reg [8:0]  hop;                  // dem mau den khung tiep theo
    reg        frame_req;
    reg [8:0]  frame_start;
    always @(posedge clk) begin
        if (s_valid) aring[wp] <= s_data;
    end
    always @(posedge clk) begin
        frame_req <= 1'b0;
        if (rst) begin
            wp <= 0; hop <= 9'd399;
        end else if (s_valid) begin
            wp <= wp + 1'b1;
            if (hop == 0) begin
                frame_req <= 1'b1;
                frame_start <= wp + 9'd1 - 9'd400;       // (n+1-400) mod 512
                hop <= 9'd159;
            end else hop <= hop - 1'b1;
        end
    end

    // ---------------- cap mau cho Hamming + FFT ----------------
    localparam F_IDLE = 0, F_FEED = 1, F_WAIT = 2, F_LOG = 3;
    reg [1:0]  fstate;
    reg [8:0]  idx;
    reg [15:0] fcount;               // so khung FFT da xu ly
    reg        rd_v;
    reg [8:0]  rd_i;
    reg signed [15:0] a_q;
    always @(posedge clk) a_q <= aring[frame_start + idx];

    wire        fft_start = (fstate == F_IDLE) && frame_req && !rst;
    wire        win_valid;
    wire signed [15:0] win_data;
    wire [8:0]  win_idx;
    wire        win_sof, win_eof;
    windowing u_win (
        .clk(clk), .rst_n(!rst), .bypass(1'b0),
        .in_valid(rd_v), .in_data(a_q), .in_idx(rd_i),
        .in_sof(rd_i == 9'd0), .in_eof(rd_i == 9'd399),
        .out_valid(win_valid), .out_data(win_data), .out_idx(win_idx),
        .out_sof(win_sof), .out_eof(win_eof)
    );
    wire        fft_in_ready, fft_busy, fft_valid, fft_last, fft_done;
    wire signed [15:0] fft_re, fft_im;
    wire [8:0]  fft_index;
    fft_accelerator #(.HALF_SPECTRUM(1), .COS_FILE(`KWS_COS_FILE), .SIN_FILE(`KWS_SIN_FILE)) u_fft (
        .clk(clk), .rst(rst), .start(fft_start),
        .in_valid(win_valid), .in_ready(fft_in_ready), .in_data(win_data),
        .busy(fft_busy), .fft_re(fft_re), .fft_im(fft_im), .fft_index(fft_index),
        .fft_valid(fft_valid), .fft_last(fft_last), .done(fft_done)
    );

    // ---------------- mel ----------------
    reg [7:0]  mel_seg [0:256];
    reg [8:0]  mel_u   [0:256];
    reg [4:0]  log_lut [0:31];
    initial begin
        $readmemh(`KWS_MELSEG_FILE, mel_seg);
        $readmemh(`KWS_MELU_FILE,   mel_u);
        $readmemh(`KWS_LOGLUT_FILE, log_lut);
    end
    // tang 1: P va tra ROM
    reg        p_v, p_last;
    reg [31:0] p;
    reg [7:0]  seg;
    reg [8:0]  u;
    always @(posedge clk) begin
        p_v    <= fft_valid && !rst;
        p_last <= fft_valid && fft_last;
        p      <= fft_re * fft_re + fft_im * fft_im;
        seg    <= mel_seg[fft_index];
        u      <= mel_u[fft_index];
    end
    // tang 2: cong vao 20 dai
    reg [47:0] acc [0:19];
    wire [47:0] up   = p * u;                    // u * P
    wire [47:0] down = {p, 8'd0} - up;           // (256 - u) * P
    integer i;

    // ---------------- log2 ----------------
    reg [4:0]  band;
    wire [47:0] v = acc[band];
    function [5:0] msb48;                        // vi tri bit 1 cao nhat (0 neu v = 0)
        input [47:0] x;
        integer k;
        begin
            msb48 = 0;
            for (k = 0; k < 48; k = k + 1) if (x[k]) msb48 = k;
        end
    endfunction
    wire [5:0]  e    = msb48(v);
    wire [52:0] v5   = {v, 5'd0} >> e;          // (v << 5) >> e
    wire [4:0]  mant = v5[4:0];
    wire [9:0]  lg   = {e, 4'd0} + log_lut[mant];

    // vong dem log-mel
    reg [9:0] fring [0:2047];
    wire [10:0] w_addr = {m_count[5:0], band};
    always @(posedge clk) begin
        rd_data <= fring[rd_addr];
        if (fstate == F_LOG) fring[w_addr] <= lg;
    end

    always @(posedge clk) begin
        rd_v <= 1'b0;
        if (rst) begin
            fstate <= F_IDLE; fcount <= 0; m_count <= 0; idx <= 0;
        end else begin
            // cong mel (chay khi FFT xuat bin)
            if (p_v) begin
                if (seg < 8'd20)               acc[seg[4:0]]       <= acc[seg[4:0]] + up;
                if (seg >= 8'd1 && seg <= 8'd20) acc[seg[4:0] - 1'b1] <= acc[seg[4:0] - 1'b1] + down;
            end
            case (fstate)
                F_IDLE: if (fft_start) begin
                    if (!fcount[0]) for (i = 0; i < 20; i = i + 1) acc[i] <= 48'd0;   // khung chan: bat dau cap moi
                    idx <= 0; fstate <= F_FEED;
                end
                F_FEED: begin                    // doc 400 mau, moi chu ky 1 mau
                    rd_v <= 1'b1; rd_i <= idx;
                    if (idx == 9'd399) fstate <= F_WAIT;
                    else idx <= idx + 1'b1;
                end
                F_WAIT: if (p_v && p_last) begin  // bin 256 vua cong xong o canh nay
                    fcount <= fcount + 1'b1;
                    if (fcount[0]) begin band <= 0; fstate <= F_LOG; end
                    else fstate <= F_IDLE;
                end
                F_LOG: begin
                    if (band == 5'd19) begin m_count <= m_count + 1'b1; fstate <= F_IDLE; end
                    else band <= band + 1'b1;
                end
                default: fstate <= F_IDLE;
            endcase
        end
    end
endmodule
`default_nettype wire
