// ============================================================================
// kws_cnn.v - Mang tich chap 1 chieu int8 (4 lop conv + max theo thoi gian + fc)
// ----------------------------------------------------------------------------
// Tinh DUNG nhu kws_common.int_inference (Python). Mot bo nhan-cong (MAC) chay tuan tu:
//
//   acc[t][o] = b[o] + sum_{j<K*C} W[o][j] * x[t*S*C + j]      (W int8, x 0..127, acc int32)
//   y[t][o]   = clip((acc + 2^(sh-1)) >>> sh, 0, 127)
//
// Bo dem luu "khung truoc, kenh sau" nen moi noron doc K*C byte LIEN TIEP.
// Lop conv cuoi: lay max theo thoi gian cua tung kenh (gmax). Lop fc: 9 diem so int32.
// Sau do chon lop + nguong -> ma lenh 0..8 (cung ma voi voice_led_controller.v).
//
// Hai bo dem A/B (1024 x 7 bit) doi vai sau moi lop: lop 0 doc A ghi B, lop 1 doc B ghi A, ...
// Dau vao (49x20) duoc ghi vao A qua cong load_* truoc khi start.
// Thoi gian: ~1 chu ky / MAC + 4 chu ky / noron -> ~190k chu ky (~7 ms o 27 MHz).
// ============================================================================
`timescale 1ns/1ps
`default_nettype none
module kws_cnn (
    input  wire              clk,
    input  wire              rst,
    // ghi dau vao vao bo dem A
    input  wire              load_we,
    input  wire [9:0]        load_addr,
    input  wire [6:0]        load_data,
    // chay
    input  wire              start,
    input  wire [9:0]        level,         // muc dinh cua doan (log2 Q4), de chan im lang
    output reg               busy,
    output reg               done,          // xung 1 chu ky khi co ket qua
    output reg  [3:0]        cmd,           // 0..6 = zero..six, 7 = unknown, 8 = silence
    // diem so (de kiem chung): xung moi khi tinh xong 1 diem so
    output reg               logit_valid,
    output reg  [3:0]        logit_idx,
    output reg signed [31:0] logit_val
);
`include "kws_params.vh"

    // ---------------- bo nho ----------------
    reg signed [7:0]  wrom [0:W_TOTAL-1];
    reg signed [31:0] brom [0:B_TOTAL-1];
    initial begin
        $readmemh(`KWS_W_FILE, wrom);
        $readmemh(`KWS_B_FILE, brom);
    end
    reg [6:0] gmax  [0:63];
    reg signed [31:0] logits [0:8];

    // ---------------- tham so lop hien tai ----------------
    reg  [2:0]  layer;
    wire [7:0]  p_c  = l_c(layer);
    wire [7:0]  p_k  = l_k(layer);
    wire [7:0]  p_o  = l_o(layer);
    wire [7:0]  p_s  = l_s(layer);
    wire [7:0]  p_to = l_to(layer);
    wire [4:0]  p_sh = l_sh(layer);
    wire [15:0] p_wb = l_wb(layer);
    wire [7:0]  p_bb = l_bb(layer);
    wire [10:0] p_kc = p_k * p_c;
    wire        is_fc   = (layer == N_CONV);
    wire        is_last = (layer == N_CONV - 1);
    wire        read_a  = !layer[0];              // lop chan doc A, lop le doc B

    // ---------------- vong lap ----------------
    localparam S_IDLE = 0, S_NSTART = 1, S_RUN = 2, S_DRAIN = 3, S_ARG = 4, S_DONE = 5;
    reg [2:0]  state;
    reg [7:0]  t, o;
    reg [10:0] j;
    reg [15:0] wptr;           // dia chi trong so dau tien cua noron hien tai
    reg [9:0]  xbase;          // t * S * C
    reg        first;

    // cong doc dong bo (tre 1 chu ky)
    wire        issue = (state == S_RUN);
    wire [15:0] w_addr = wptr + j;
    wire [9:0]  x_addr = xbase + j[9:0];
    reg signed [7:0]  w_q;
    reg signed [31:0] b_q;
    reg        [6:0]  g_q;
    reg               sel_a, sel_fc;
    always @(posedge clk) begin
        w_q    <= wrom[w_addr];
        b_q    <= brom[p_bb + o];
        g_q    <= gmax[j[5:0]];
        sel_a  <= read_a;
        sel_fc <= is_fc;
    end

    // ong dan: v1 = du lieu doc da co, v2 = tich da co
    reg v1, v2, last1, last2;
    reg signed [15:0] prod;
    reg signed [31:0] acc;
    wire signed [31:0] sum_now = acc + prod;
    wire signed [31:0] rnd     = sum_now + (32'sd1 <<< (p_sh - 1));
    wire signed [31:0] shr     = rnd >>> p_sh;
    wire [6:0]  y = shr[31] ? 7'd0 : (shr > 32'sd127 ? 7'd127 : shr[6:0]);
    wire        n_done = v2 && last2;            // noron hien tai vua cong xong phan tu cuoi
    wire [9:0]  y_addr = t * p_o + o;
    // hai bo dem A/B: moi bo 1 cong ghi + 1 cong doc co thanh ghi -> Gowin dat vao BSRAM
    wire [6:0] qa, qb;
    wire       drain_wr = (state == S_DRAIN) && n_done && !is_fc;
    kws_ram #(.AW(10), .DW(7)) u_buf_a (
        .clk(clk),
        .we(load_we || (drain_wr && !read_a)), .waddr(load_we ? load_addr : y_addr), .wdata(load_we ? load_data : y),
        .raddr(x_addr), .rdata(qa)
    );
    kws_ram #(.AW(10), .DW(7)) u_buf_b (
        .clk(clk), .we(drain_wr && read_a), .waddr(y_addr), .wdata(y),
        .raddr(x_addr), .rdata(qb)
    );
    wire [6:0] x_q = sel_fc ? g_q : (sel_a ? qa : qb);

    // ---------------- chon lop ----------------
    reg [3:0] ai;                                // chi so dang xet khi tim 2 diem cao nhat
    reg [3:0] top, sec;
    reg signed [31:0] top_v, sec_v;
    wire signed [31:0] cur_v = logits[ai];
    wire signed [32:0] gap = {top_v[31], top_v} - {sec_v[31], sec_v};
    localparam signed [32:0] MARGIN33 = MARGIN;

    integer i;
    always @(posedge clk) begin
        done <= 1'b0;
        logit_valid <= 1'b0;
        if (rst) begin
            state <= S_IDLE; busy <= 1'b0; cmd <= 4'd8;
            v1 <= 0; v2 <= 0; last1 <= 0; last2 <= 0;
        end else begin
            // ong dan MAC
            v1 <= issue;
            last1 <= issue && (j == p_kc - 1);
            v2 <= v1;
            last2 <= last1;
            prod <= w_q * $signed({1'b0, x_q});
            if (state == S_RUN && first) acc <= b_q;
            else if (v2) acc <= sum_now;

            case (state)
                S_IDLE: if (start) begin
                    busy <= 1'b1; layer <= 0; t <= 0; o <= 0;
                    wptr <= l_wb(0); xbase <= 0;
                    for (i = 0; i < 64; i = i + 1) gmax[i] <= 7'd0;
                    state <= S_NSTART;
                end
                S_NSTART: begin                  // b_q (bias cua noron o) san sang o chu ky sau
                    j <= 0; first <= 1'b1; state <= S_RUN;
                end
                S_RUN: begin
                    first <= 1'b0;
                    if (j == p_kc - 1) state <= S_DRAIN;
                    else j <= j + 1'b1;
                end
                S_DRAIN: if (n_done) begin
                    // ghi ket qua noron
                    if (is_fc) begin
                        logits[o] <= sum_now;
                        logit_valid <= 1'b1; logit_idx <= o[3:0]; logit_val <= sum_now;
                    end else begin
                        if (is_last && y > gmax[o[5:0]]) gmax[o[5:0]] <= y;
                    end
                    // noron / khung / lop tiep theo
                    if (o + 1 < p_o) begin
                        o <= o + 1'b1; wptr <= wptr + p_kc; state <= S_NSTART;
                    end else if (t + 1 < p_to) begin
                        o <= 0; t <= t + 1'b1; wptr <= p_wb;
                        xbase <= xbase + p_s * p_c; state <= S_NSTART;
                    end else if (!is_fc) begin
                        layer <= layer + 1'b1; o <= 0; t <= 0;
                        wptr <= l_wb(layer + 1'b1); xbase <= 0; state <= S_NSTART;
                    end else begin
                        // logits[0], logits[1] da ghi tu truoc: lam 2 lop cao nhat ban dau
                        if (logits[1] > logits[0]) begin top <= 4'd1; top_v <= logits[1]; sec <= 4'd0; sec_v <= logits[0]; end
                        else begin top <= 4'd0; top_v <= logits[0]; sec <= 4'd1; sec_v <= logits[1]; end
                        ai <= 4'd2;
                        state <= S_ARG;
                    end
                end
                S_ARG: begin                     // xet lan luot logits[2..8]; bang nhau thi giu lop dung truoc
                    if (cur_v > top_v) begin
                        sec <= top; sec_v <= top_v; top <= ai; top_v <= cur_v;
                    end else if (cur_v > sec_v) begin
                        sec <= ai; sec_v <= cur_v;
                    end
                    if (ai == 4'd8) state <= S_DONE;
                    else ai <= ai + 1'b1;
                end
                S_DONE: begin
                    if (level < LEVEL_MIN)            cmd <= 4'd8;
                    else if (top >= 4'd7)             cmd <= top;
                    else if (gap < MARGIN33)          cmd <= 4'd7;
                    else                              cmd <= top;
                    done <= 1'b1; busy <= 1'b0; state <= S_IDLE;
                end
                default: state <= S_IDLE;
            endcase
        end
    end
endmodule
`default_nettype wire
