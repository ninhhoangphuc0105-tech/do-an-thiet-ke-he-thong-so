// ============================================================================
// windowing.v  -  Nhan moi frame voi cua so Hamming
// ----------------------------------------------------------------------------
// Do an TKHTS nhom 8 - Khoi thu am va tien xu ly
//
//   y[n] = round( x[n] * w[n] / 2^15 ),   w[n] = 0.54 - 0.46*cos(2*pi*n/399)
//
// * w[n] luu trong hamming_rom.v (400 he so Q1.15, sinh boi golden_window.py).
// * Dia chi ROM = in_idx (vi tri mau trong frame, lay tu frame_buffer).
// * 1 bo nhan 16x16 co dau (Gowin suy ra 1 khoi DSP MULT18X18).
// * Pipeline 3 tang, nhan 1 mau moi chu ky:
//     T0: dia chi ROM       T1: doc he so + tre du lieu
//     T2: nhan              T3: lam tron + bao hoa -> dau ra
// * Tin hieu sof/eof/idx di kem du lieu qua pipeline.
// * Vi |w| <= 1 nen |y| <= |x|: khong tran so (bao hoa chi de an toan).
// ============================================================================
module windowing #(
    parameter DATA_W = 16,
    parameter IDX_W  = 9
)(
    input  wire                     clk,
    input  wire                     rst_n,
    input  wire                     bypass,

    input  wire                     in_valid,
    input  wire signed [DATA_W-1:0] in_data,
    input  wire [IDX_W-1:0]         in_idx,
    input  wire                     in_sof,
    input  wire                     in_eof,

    output reg                      out_valid,
    output reg  signed [DATA_W-1:0] out_data,
    output reg  [IDX_W-1:0]         out_idx,
    output reg                      out_sof,
    output reg                      out_eof
);

    // ---------------- T1: ROM he so (doc co thanh ghi) ----------------
    wire [15:0] coef;
    hamming_rom u_rom (.clk(clk), .addr(in_idx), .q(coef));

    reg                     v1, s1, e1;
    reg signed [DATA_W-1:0] x1;
    reg [IDX_W-1:0]         i1;

    // ---------------- T2: nhan ----------------
    reg                     v2, s2, e2;
    reg signed [DATA_W-1:0] x2;
    reg [IDX_W-1:0]         i2;
    reg signed [DATA_W+16:0] prod;   // x (16 bit co dau) * w (16 bit duong)

    // ---------------- T3: lam tron + bao hoa ----------------
    wire signed [DATA_W+16:0] prod_rnd = (prod + (1 <<< 14)) >>> 15;
    localparam signed [DATA_W-1:0] MAXV = {1'b0, {(DATA_W-1){1'b1}}};
    localparam signed [DATA_W-1:0] MINV = {1'b1, {(DATA_W-1){1'b0}}};
    wire signed [DATA_W-1:0] y_sat = (prod_rnd > $signed(MAXV)) ? MAXV :
                                     (prod_rnd < $signed(MINV)) ? MINV :
                                     prod_rnd[DATA_W-1:0];

    always @(posedge clk) begin
        if (!rst_n) begin
            v1 <= 1'b0; s1 <= 1'b0; e1 <= 1'b0;
            v2 <= 1'b0; s2 <= 1'b0; e2 <= 1'b0;
            out_valid <= 1'b0; out_sof <= 1'b0; out_eof <= 1'b0;
            x1 <= 0; i1 <= 0; x2 <= 0; i2 <= 0; prod <= 0;
            out_data <= 0; out_idx <= 0;
        end else begin
            // T1
            v1 <= in_valid; s1 <= in_valid & in_sof; e1 <= in_valid & in_eof;
            x1 <= in_data;  i1 <= in_idx;
            // T2: coef da san sang (ROM tre 1 nhip, cung luc voi x1)
            v2 <= v1; s2 <= s1; e2 <= e1; x2 <= x1; i2 <= i1;
            prod <= x1 * $signed({1'b0, coef});
            // T3
            out_valid <= v2;
            out_sof   <= s2;
            out_eof   <= e2;
            out_idx   <= i2;
            out_data  <= bypass ? x2 : y_sat;
        end
    end

endmodule
