`timescale 1ns/1ps
`default_nettype none
// Chuc nang: ROM 256 twiddle cho FFT 512, W=cos-j*sin.
// Port: clk, en; index unsigned8; cos_q/sin_q signed16 Q1.15.
// Latency: 1 canh len khi en=1; en=0 giu output; khong reset ROM.
// sin_q luu sin DUONG. +1 duoc luong tu thanh 32767, khong bypass W0.
module twiddle_rom #(
    parameter COS_FILE = "rom/twiddle_cos.hex",
    parameter SIN_FILE = "rom/twiddle_sin.hex"
) (
    input wire clk,
    input wire en,
    input wire [7:0] index,
    output reg signed [15:0] cos_q,
    output reg signed [15:0] sin_q
);
    reg signed [15:0] cos_mem [0:255];
    reg signed [15:0] sin_mem [0:255];
    initial begin
        $readmemh(COS_FILE, cos_mem);
        $readmemh(SIN_FILE, sin_mem);
    end
    always @(posedge clk) begin
        if (en) begin
            cos_q <= cos_mem[index];
            sin_q <= sin_mem[index];
        end
    end
endmodule
`default_nettype wire
