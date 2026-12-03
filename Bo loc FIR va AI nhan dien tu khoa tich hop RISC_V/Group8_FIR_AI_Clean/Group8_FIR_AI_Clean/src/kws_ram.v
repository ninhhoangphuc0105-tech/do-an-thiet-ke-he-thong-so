// kws_ram.v - RAM 1 cong ghi + 1 cong doc dong bo (doc tre 1 chu ky), khong reset -> Gowin dat vao BSRAM.
// Cung kieu voi clip_block_ram.v cua nhom.
`timescale 1ns/1ps
`default_nettype none
module kws_ram #(parameter AW = 10, parameter DW = 8) (
    input  wire          clk,
    input  wire          we,
    input  wire [AW-1:0] waddr,
    input  wire [DW-1:0] wdata,
    input  wire [AW-1:0] raddr,
    output reg  [DW-1:0] rdata
);
    (* syn_ramstyle = "block_ram" *) reg [DW-1:0] mem [0:(1<<AW)-1];
    always @(posedge clk) begin
        if (we) mem[waddr] <= wdata;
        rdata <= mem[raddr];
    end
endmodule
`default_nettype wire
