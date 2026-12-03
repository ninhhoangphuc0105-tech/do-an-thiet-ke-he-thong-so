`timescale 1ns/1ps
`default_nettype none
// Chuc nang: mot butterfly to hop radix-2 DIT, scale 1/2.
// Port: ar,ai,br,bi,wr,si signed16 Q1.15; yr0,yi0,yr1,yi1 cung Q1.15.
// Latency: to hop, controller chot ket qua tai CALC.
// 4 phep nhan signed16x16; t signed33; tong signed34.
// t=(br+j*bi)*(wr-j*si); y=(a +/- t)/2.
// Giu Q30 den cuoi: (a<<15 +/- t + 32768) >>> 16, roi saturate.
module butterfly (
    input wire signed [15:0] ar, ai, br, bi, wr, si,
    output wire signed [15:0] yr0, yi0, yr1, yi1
);
    wire signed [31:0] p0, p1, p2, p3;
    wire signed [32:0] tr, ti;
    wire signed [33:0] ar15, ai15, tr_ext, ti_ext;
    wire signed [33:0] sum_r, sum_i, diff_r, diff_i;
    assign p0 = br * wr;
    assign p1 = bi * si;
    assign p2 = bi * wr;
    assign p3 = br * si;
    assign tr = {p0[31], p0} + {p1[31], p1};
    assign ti = {p2[31], p2} - {p3[31], p3};
    // Mo rong TRUOC khi dich; concat chi duoc dung de tao bit sign-extension.
    assign ar15 = $signed({{18{ar[15]}}, ar}) <<< 15;
    assign ai15 = $signed({{18{ai[15]}}, ai}) <<< 15;
    assign tr_ext = {tr[32], tr};
    assign ti_ext = {ti[32], ti};
    assign sum_r = ar15 + tr_ext;
    assign sum_i = ai15 + ti_ext;
    assign diff_r = ar15 - tr_ext;
    assign diff_i = ai15 - ti_ext;

    function [15:0] round_sat;
        input signed [33:0] value;
        reg signed [33:0] rounded;
        begin
            rounded = (value + 34'sd32768) >>> 16;
            if (rounded > 34'sd32767) round_sat = 16'h7fff;
            else if (rounded < -34'sd32768) round_sat = 16'h8000;
            else round_sat = rounded[15:0];
        end
    endfunction
    assign yr0 = round_sat(sum_r);
    assign yi0 = round_sat(sum_i);
    assign yr1 = round_sat(diff_r);
    assign yi1 = round_sat(diff_i);
endmodule
`default_nettype wire
