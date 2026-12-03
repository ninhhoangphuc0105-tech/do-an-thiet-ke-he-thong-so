`timescale 1ns/1ps
`default_nettype none
// Chuc nang: FIR 63 tap; delay line + 1 multiplier + accumulator.
// Port: clk, rst dong bo active-high; in_valid/in_ready handshake;
//       in_data signed[15:0], filter_select[1:0]; busy;
//       out_data signed[15:0], out_valid xung 1 chu ky, khong out_ready.
// So hoc: input/he so Q1.15; product signed32 Q2.30; accumulator signed40.
// Output = sat16((accumulator + 16384) >>> 15), diem nua ve +vo cung.
// E0 nhan input, E1/E2 FETCH/MAC tap0, E125/E126 tap62, E127 output.
// Bank duoc chot tai E0; doi bank khong xoa lich su; bank3 dung LP.
// Latency 127 cycles, initiation interval 128 cycles; clock dich 27 MHz.
module fir_accelerator #(
    parameter LP_FILE = "rom/coeff_lp.hex",
    parameter BP_FILE = "rom/coeff_bp.hex",
    parameter HP_FILE = "rom/coeff_hp.hex"
) (
    input  wire               clk,
    input  wire               rst,
    input  wire               in_valid,
    output wire               in_ready,
    input  wire signed [15:0] in_data,
    input  wire [1:0]         filter_select,
    output wire               busy,
    output reg                out_valid,
    output reg signed [15:0]  out_data
);
    wire accept, fetch_en, mac_en, emit_en;
    wire [5:0] tap_index;
    wire signed [15:0] coeff;
    reg signed [15:0] delay_line [0:62];
    reg signed [15:0] sample_q;
    reg [1:0] bank_q;
    reg signed [39:0] accumulator;
    wire signed [31:0] product;
    wire signed [39:0] product_ext;
    integer i;

    fir_controller u_controller (
        .clk(clk), .rst(rst), .in_valid(in_valid),
        .in_ready(in_ready), .busy(busy), .accept(accept),
        .fetch_en(fetch_en), .mac_en(mac_en), .emit_en(emit_en),
        .tap_index(tap_index)
    );

    fir_coeff_rom #(
        .LP_FILE(LP_FILE), .BP_FILE(BP_FILE), .HP_FILE(HP_FILE)
    ) u_coeff_rom (
        .clk(clk), .en(fetch_en), .bank(bank_q),
        .tap_index(tap_index), .coeff(coeff)
    );

    // Hai toan hang signed16, ket qua signed32; sign-extend truoc cong.
    assign product = sample_q * coeff;
    assign product_ext = {{8{product[31]}}, product};

    function [15:0] round_sat;
        input signed [39:0] value;
        reg signed [39:0] rounded;
        begin
            rounded = (value + 40'sd16384) >>> 15;
            if (rounded > 40'sd32767)
                round_sat = 16'h7fff;
            else if (rounded < -40'sd32768)
                round_sat = 16'h8000;
            else
                round_sat = rounded[15:0];
        end
    endfunction

    always @(posedge clk) begin
        if (rst) begin
            for (i = 0; i < 63; i = i + 1)
                delay_line[i] <= 16'sd0;
            sample_q <= 16'sd0;
            bank_q <= 2'd0;
            accumulator <= 40'sd0;
            out_data <= 16'sd0;
            out_valid <= 1'b0;
        end else begin
            out_valid <= 1'b0;
            if (accept) begin
                // Dich chi khi handshake; giu nguyen trong luc tinh MAC.
                for (i = 62; i > 0; i = i - 1)
                    delay_line[i] <= delay_line[i-1];
                delay_line[0] <= in_data;
                bank_q <= (filter_select == 2'd3) ? 2'd0 : filter_select;
                accumulator <= 40'sd0;
            end
            if (fetch_en)
                sample_q <= delay_line[tap_index];
            if (mac_en)
                accumulator <= accumulator + product_ext;
            if (emit_en) begin
                // Tap62 da duoc cong o canh truoc; khong bo mat tap cuoi.
                out_data <= round_sat(accumulator);
                out_valid <= 1'b1;
            end
        end
    end
endmodule
`default_nettype wire
