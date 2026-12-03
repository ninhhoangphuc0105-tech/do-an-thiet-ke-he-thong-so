// ============================================================================
// ws2812.v - Dieu khien 1 den RGB WS2812 (den RGB co san tren Tang Nano 20K)
// ----------------------------------------------------------------------------
// WS2812 nhan 24 bit theo thu tu G7..G0 R7..R0 B7..B0 (bit cao truoc), moi bit dai 1.25 us:
//   bit 0: muc 1 trong ~0.4 us roi muc 0      bit 1: muc 1 trong ~0.8 us roi muc 0
// Sau 24 bit, giu muc 0 > 50 us (o day 300 us) thi den chot mau. Khoi nay gui lai mau lien tuc.
// ============================================================================
`timescale 1ns/1ps
`default_nettype none
module ws2812 #(
    parameter CLK_HZ = 27000000
) (
    input  wire        clk,
    input  wire        reset,
    input  wire [23:0] rgb,          // 0xRRGGBB
    output reg         dout
);
    localparam integer T_BIT   = CLK_HZ / 800000;      // 1.25 us  (33 chu ky o 27 MHz)
    localparam integer T_HIGH0 = CLK_HZ / 2500000;     // 0.40 us  (10)
    localparam integer T_HIGH1 = CLK_HZ / 1250000;     // 0.80 us  (21)
    localparam integer T_RESET = CLK_HZ / 3333;        // 300 us   (8100)

    reg [23:0] shift;                // du lieu dang gui (GRB)
    reg [4:0]  bit_n;                // so bit con lai
    reg [13:0] cnt;
    reg        sending;

    always @(posedge clk) begin
        if (reset) begin
            dout <= 1'b0; sending <= 1'b0; cnt <= 0; bit_n <= 0; shift <= 0;
        end else if (!sending) begin
            // khoang nghi (reset) giua hai lan gui
            dout <= 1'b0;
            if (cnt == T_RESET - 1) begin
                cnt <= 0; sending <= 1'b1; bit_n <= 5'd24;
                shift <= {rgb[15:8], rgb[23:16], rgb[7:0]};      // RRGGBB -> GRB
            end else cnt <= cnt + 1'b1;
        end else begin
            // gui tung bit
            dout <= (cnt < (shift[23] ? T_HIGH1 : T_HIGH0));
            if (cnt == T_BIT - 1) begin
                cnt <= 0;
                shift <= {shift[22:0], 1'b0};
                if (bit_n == 5'd1) sending <= 1'b0;
                bit_n <= bit_n - 1'b1;
            end else cnt <= cnt + 1'b1;
        end
    end
endmodule
`default_nettype wire
