// ============================================================================
// dc_removal.v  -  Bo loc chan DC (DC-blocking IIR bac 1)
// ----------------------------------------------------------------------------
// Do an TKHTS nhom 8 - Khoi thu am va tien xu ly
//
//   y[n] = x[n] - x[n-1] + a * y[n-1],      a = 1 - 2^-K
//
// * a*y = y - (y >>> K)  ->  KHONG can bo nhan, chi can phep dich + cong.
// * K = 8, fs = 16 kHz  ->  tan so cat ~ fs / (2*pi*2^K) ~ 10 Hz.
//   Giu nguyen giong noi (> 80 Hz), loai bo offset DC cua mic.
// * y duoc luu voi FRAC phan bit phan so (fixed-point) de tranh sai so
//   lam tron tich luy; dau ra duoc lam tron va bao hoa ve DATA_W bit.
// * Bat tay valid/ready (kieu AXI-Stream): mau duoc nhan khi in_valid & in_ready,
//   duoc lay di khi out_valid & out_ready. 1 tang thanh ghi, do tre 1 chu ky.
//   in_ready = !out_valid | out_ready  (phia sau ban -> giu mau, bao ban len truoc).
// * bypass = 1: dua thang dau vao ra dau ra (de so sanh / debug).
//
// Dinh dang: so co dau (two's complement), DATA_W bit (mac dinh 24 bit,
// dung pcm_raw cua i2s_rx de giu do phan giai truoc khi chinh gain).
// ============================================================================
module dc_removal #(
    parameter DATA_W = 24,   // do rong du lieu vao/ra
    parameter K      = 8,    // a = 1 - 2^-K
    parameter FRAC   = 8     // so bit phan so cua thanh ghi y
)(
    input  wire                     clk,
    input  wire                     rst_n,     // reset muc thap, dong bo
    input  wire                     bypass,

    input  wire                     in_valid,
    output wire                     in_ready,
    input  wire signed [DATA_W-1:0] in_data,

    output reg                      out_valid,
    input  wire                     out_ready,
    output reg  signed [DATA_W-1:0] out_data
);

    // Do rong thanh ghi tich luy: du lieu + 2 bit du tru + phan so
    localparam ACC_W = DATA_W + 2 + FRAC;

    reg  signed [DATA_W-1:0] x_prev;   // x[n-1]
    reg  signed [ACC_W-1:0]  y_acc;    // y[n-1] * 2^FRAC

    // ---------------- Tinh y[n] (to hop) ----------------
    wire signed [DATA_W:0]   diff   = in_data - x_prev;               // x[n]-x[n-1]
    wire signed [ACC_W-1:0]  diff_s = $signed(diff) <<< FRAC;         // * 2^FRAC
    wire signed [ACC_W-1:0]  y_new  = diff_s + y_acc - (y_acc >>> K); // + a*y[n-1]

    // ---------------- Lam tron + bao hoa ve DATA_W bit ----------------
    wire signed [ACC_W-1:0]  y_rnd  = y_new + $signed({{(ACC_W-FRAC){1'b0}}, 1'b1, {(FRAC-1){1'b0}}});
    wire signed [ACC_W-FRAC-1:0] y_int = y_rnd >>> FRAC;              // DATA_W+2 bit

    localparam signed [DATA_W-1:0] MAXV = {1'b0, {(DATA_W-1){1'b1}}};
    localparam signed [DATA_W-1:0] MINV = {1'b1, {(DATA_W-1){1'b0}}};

    wire pos_ovf = (y_int > $signed(MAXV));
    wire neg_ovf = (y_int < $signed(MINV));
    wire signed [DATA_W-1:0] y_sat = pos_ovf ? MAXV :
                                     neg_ovf ? MINV : y_int[DATA_W-1:0];

    // ---------------- Bat tay ----------------
    assign in_ready = !out_valid || out_ready;
    wire   accept   = in_valid && in_ready;

    // ---------------- Thanh ghi ----------------
    always @(posedge clk) begin
        if (!rst_n) begin
            x_prev    <= {DATA_W{1'b0}};
            y_acc     <= {ACC_W{1'b0}};
            out_valid <= 1'b0;
            out_data  <= {DATA_W{1'b0}};
        end else begin
            if (out_valid && out_ready)
                out_valid <= 1'b0;
            if (accept) begin
                out_valid <= 1'b1;
                x_prev   <= in_data;
                y_acc    <= y_new;
                out_data <= bypass ? in_data : y_sat;
            end
        end
    end

endmodule
