// ============================================================================
// normalization.v  -  Chinh bien do (gain) + lam tron + bao hoa ve 16 bit
// ----------------------------------------------------------------------------
// Do an TKHTS nhom 8 - Khoi thu am va tien xu ly
//
//   out = sat16( round( in * 2^gain_shift / 2^(IN_W-OUT_W) ) )
//
// * Vao IN_W = 24 bit (sau dc_removal), ra OUT_W = 16 bit (Q1.15).
// * gain_shift = 0..15  ->  gain = 1, 2, 4, ... (moi buoc +6 dB, toi da +90 dB).
//   gain_shift = 0: chi lay 16 bit cao (co lam tron).
//   Ly do: mic INMP441 voi giong noi thuong cho bien do nho (vai chuc dB duoi
//   full-scale) -> neu cat ngay 16 bit cao se mat do phan giai; khuech dai
//   tren 24 bit roi moi cat ve 16 bit.
// * Lam tron: cong 0.5 LSB roi dich phai so hoc (round half up).
// * Bao hoa: vuot +32767 -> 32767, duoi -32768 -> -32768; bao co `clip`
//   (1 chu ky, cung luc out_valid) va co dinh `clip_sticky` cho RISC-V doc.
// * Bat tay valid/ready: nhan khi in_valid & in_ready, giao khi out_valid & out_ready.
//   1 tang thanh ghi, do tre 1 chu ky. Khong dung bo nhan (chi dich bit).
// * gain_shift duoc chot cung luc voi mau (doi gain khong anh huong mau dang giu).
// ============================================================================
module normalization #(
    parameter IN_W  = 24,
    parameter OUT_W = 16
)(
    input  wire                    clk,
    input  wire                    rst_n,        // reset muc thap, dong bo
    input  wire [3:0]              gain_shift,   // 0..15
    input  wire                    clr_clip,     // xoa co clip_sticky

    input  wire                    in_valid,
    output wire                    in_ready,
    input  wire signed [IN_W-1:0]  in_data,

    output reg                     out_valid,
    input  wire                    out_ready,
    output reg  signed [OUT_W-1:0] out_data,
    output reg                     clip,         // mau hien tai bi bao hoa
    output reg                     clip_sticky   // da tung bao hoa
);

    localparam S   = IN_W - OUT_W;      // so bit dich phai co dinh (8)
    localparam EXT = IN_W + 16;         // du rong cho dich trai toi da 15 bit

    // in * 2^gain_shift (mo rong dau truoc khi dich)
    wire signed [EXT-1:0] x_ext    = in_data;
    wire signed [EXT-1:0] x_gain   = x_ext <<< gain_shift;

    // lam tron: + 2^(S-1) roi >>> S
    wire signed [EXT-1:0] half     = (S > 0) ? ({{(EXT-1){1'b0}}, 1'b1} <<< (S-1)) : {EXT{1'b0}};
    wire signed [EXT-1:0] x_rnd    = (x_gain + half) >>> S;

    localparam signed [OUT_W-1:0] MAXV = {1'b0, {(OUT_W-1){1'b1}}};
    localparam signed [OUT_W-1:0] MINV = {1'b1, {(OUT_W-1){1'b0}}};

    wire pos_ovf = (x_rnd > $signed(MAXV));
    wire neg_ovf = (x_rnd < $signed(MINV));
    wire signed [OUT_W-1:0] y_sat = pos_ovf ? MAXV :
                                    neg_ovf ? MINV : x_rnd[OUT_W-1:0];

    assign in_ready = !out_valid || out_ready;
    wire   accept   = in_valid && in_ready;

    always @(posedge clk) begin
        if (!rst_n) begin
            out_valid   <= 1'b0;
            out_data    <= {OUT_W{1'b0}};
            clip        <= 1'b0;
            clip_sticky <= 1'b0;
        end else begin
            clip      <= 1'b0;
            if (out_valid && out_ready)
                out_valid <= 1'b0;
            if (accept) begin
                out_valid <= 1'b1;
                out_data <= y_sat;
                clip     <= pos_ovf | neg_ovf;
            end
            if (clr_clip)
                clip_sticky <= 1'b0;
            else if (accept && (pos_ovf || neg_ovf))
                clip_sticky <= 1'b1;
        end
    end

endmodule
