// ============================================================================
// kws_trigger.v - Phat hien "co nguoi vua noi" va chon doan 1 giay (dung nhu kws_stream.trigger_events)
// ----------------------------------------------------------------------------
//   E[b] = (sum_{160 mau} (x[n]-x[n-1])^2) >> 8         nang luong khoi b (hieu x[n]-x[n-1] bo u tan so thap)
//   S[b] = E[b-29] + ... + E[b]                          cong truot 30 khoi (0.3 giay)
//   nen  : 32 khoi dau = S; sau do giam ngay neu S nho hon, tang cham 1/128 moi khoi
//   IDLE   : S > max(16*nen, 2^19)  -> ACTIVE
//   ACTIVE : theo doi dinh cua S; dinh khong tang trong 40 khoi -> yeu cau nhan dien
//            doan 1 giay bat dau o khung log-mel m0 = max(0, (khoi_dinh - 64) >> 1)
//   HOLDOFF: nghi 30 khoi;  QUIET: cho S <= nguong roi ve IDLE
// Khong can phep chia; chi 1 bo nhan 17x17 cho x^2.
// ============================================================================
`timescale 1ns/1ps
`default_nettype none
module kws_trigger (
    input  wire               clk,
    input  wire               rst,
    input  wire               s_valid,
    input  wire signed [15:0] s_data,
    output reg                req,          // xung: yeu cau nhan dien
    output reg  [15:0]        req_m0,
    output wire               active        // dang nghe thay tieng (de bat den bao)
);
    localparam [33:0] FLOOR_INIT = 34'h3_FFFF_FFFF;
    localparam [38:0] ABS_MIN    = 39'd1 << 19;

    reg signed [15:0] prev;
    reg [7:0]  n160;
    reg [41:0] eacc;
    reg [31:0] b;                       // so khoi da xong
    reg [33:0] hist [0:31];
    reg [38:0] s;
    reg [33:0] floor_r;
    reg [1:0]  state;
    reg [38:0] peak;
    reg [31:0] pb;
    reg [4:0]  wait_n;
    localparam IDLE = 0, ACT = 1, HOLDOFF = 2, QUIET = 3;
    assign active = (state == ACT);

    wire signed [16:0] d  = s_data - prev;
    wire [33:0]        d2 = d * d;
    wire [41:0]        esum = eacc + d2;
    wire [33:0]        eb = esum >> 8;               // dung khi day khoi
    wire [38:0]        s_new = (b >= 32'd30) ? s + eb - hist[(b - 32'd30) & 31] : s + eb;
    wire [38:0]        fl16  = {floor_r, 4'd0};
    wire [38:0]        thr   = (fl16 > ABS_MIN) ? fl16 : ABS_MIN;
    wire [34:0]        fl_up = floor_r + (floor_r >> 7) + 1'b1;
    wire [31:0]        m0_raw = (pb - 32'd64) >> 1;

    always @(posedge clk) begin
        req <= 1'b0;
        if (rst) begin
            prev <= 0; n160 <= 0; eacc <= 0; b <= 0; s <= 0;
            floor_r <= FLOOR_INIT; state <= IDLE; peak <= 0; pb <= 0; wait_n <= 0;
        end else if (s_valid) begin
            prev <= s_data;
            if (n160 != 8'd159) begin
                n160 <= n160 + 1'b1; eacc <= esum;
            end else begin
                // het khoi b: cap nhat tong truot va may trang thai
                n160 <= 0; eacc <= 0;
                hist[b[4:0]] <= eb;
                s <= s_new;
                b <= b + 1'b1;
                case (state)
                    IDLE:
                        if (b < 32)                 floor_r <= (s_new > {5'd0, FLOOR_INIT}) ? FLOOR_INIT : s_new[33:0];
                        else if (s_new > thr)       begin state <= ACT; peak <= s_new; pb <= b; end
                        else if (s_new < {5'd0, floor_r}) floor_r <= s_new[33:0];
                        else                        floor_r <= fl_up[34] ? FLOOR_INIT : fl_up[33:0];
                    ACT:
                        if (s_new > peak)           begin peak <= s_new; pb <= b; end
                        else if (b - pb >= 32'd40) begin
                            req <= 1'b1;
                            req_m0 <= (pb < 32'd64) ? 16'd0 : m0_raw[15:0];
                            state <= HOLDOFF; wait_n <= 5'd30;
                        end
                    HOLDOFF: begin
                        wait_n <= wait_n - 1'b1;
                        if (wait_n == 5'd1) state <= QUIET;
                    end
                    QUIET:
                        if (s_new <= thr)           state <= IDLE;
                endcase
            end
        end
    end
endmodule
`default_nettype wire
