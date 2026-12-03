`timescale 1ns/1ps
`default_nettype none
// Chuc nang: FFT 512, 1 butterfly dung lai + RAM Re/Im single-port dong bo.
// Port: clk/rst active-high dong bo, start chi nhan khi !busy;
// in_data signed16 Q1.15 da Hamming, in_valid/in_ready, nhan du 400 mau;
// busy; fft_re/fft_im signed16 Q1.15, fft_index unsigned9, fft_valid/fft_last;
// done xung cung bin cuoi. Output khong backpressure, valid moi 2 cycles.
// So hoc: 9 lan scale 1/2 => FFT(input)/512, bit-exact voi Python.
// Latency tu input399: bin0 +11634, bin cuoi +12656/+12146 full/half.
// Reset huy frame, KHONG reset RAM; moi frame ghi de du 512 dia chi.
module fft_accelerator #(
    parameter HALF_SPECTRUM = 0,
    parameter COS_FILE = "rom/twiddle_cos.hex",
    parameter SIN_FILE = "rom/twiddle_sin.hex"
) (
    input wire clk, rst, start,
    input wire in_valid,
    output wire in_ready,
    input wire signed [15:0] in_data,
    output wire busy,
    output reg signed [15:0] fft_re, fft_im,
    output reg [8:0] fft_index,
    output reg fft_valid, fft_last,
    output wire done
);
    wire [8:0] mem_addr, out_index;
    wire [7:0] twiddle_index;
    wire load_en, pad_en, read_en, write_a_en, write_b_en;
    wire latch_a_en, calc_en, twiddle_en, emit_en, out_last;
    wire mem_write;
    reg signed [15:0] mem_re [0:511];
    reg signed [15:0] mem_im [0:511];
    reg signed [15:0] ram_re_q, ram_im_q, ar_q, ai_q;
    reg signed [15:0] yr0_q, yi0_q, yr1_q, yi1_q;
    wire signed [15:0] wr, si, yr0, yi0, yr1, yi1;
    reg signed [15:0] write_re, write_im;

    fft_controller #(.HALF_SPECTRUM(HALF_SPECTRUM)) u_controller (
        .clk(clk), .rst(rst), .start(start), .in_valid(in_valid),
        .in_ready(in_ready), .busy(busy), .mem_addr(mem_addr),
        .load_en(load_en), .pad_en(pad_en), .read_en(read_en),
        .write_a_en(write_a_en), .write_b_en(write_b_en),
        .latch_a_en(latch_a_en), .calc_en(calc_en), .twiddle_en(twiddle_en),
        .emit_en(emit_en), .twiddle_index(twiddle_index),
        .out_index(out_index), .out_last(out_last)
    );
    twiddle_rom #(.COS_FILE(COS_FILE), .SIN_FILE(SIN_FILE)) u_twiddle (
        .clk(clk), .en(twiddle_en), .index(twiddle_index), .cos_q(wr), .sin_q(si)
    );
    butterfly u_butterfly (
        .ar(ar_q), .ai(ai_q), .br(ram_re_q), .bi(ram_im_q), .wr(wr), .si(si),
        .yr0(yr0), .yi0(yi0), .yr1(yr1), .yi1(yi1)
    );
    assign mem_write = load_en || pad_en || write_a_en || write_b_en;
    assign done = fft_valid && fft_last;

    always @* begin
        write_re = 16'sd0; write_im = 16'sd0;
        if (load_en) write_re = in_data;
        else if (write_a_en) begin write_re = yr0_q; write_im = yi0_q; end
        else if (write_b_en) begin write_re = yr1_q; write_im = yi1_q; end
        // PAD mac dinh ghi 0 cho ca Re va Im.
    end

    // Khong reset mang RAM de cho phep suy luan block RAM tren FPGA.
    // Read/write khong dong thoi; khong phu thuoc che do read-during-write.
    always @(posedge clk) begin
        if (mem_write) begin
            mem_re[mem_addr] <= write_re;
            mem_im[mem_addr] <= write_im;
        end
        if (read_en) begin
            ram_re_q <= mem_re[mem_addr];
            ram_im_q <= mem_im[mem_addr];
        end
    end

    always @(posedge clk) begin
        if (rst) begin
            ar_q <= 0; ai_q <= 0;
            yr0_q <= 0; yi0_q <= 0; yr1_q <= 0; yi1_q <= 0;
            fft_re <= 0; fft_im <= 0; fft_index <= 0;
            fft_valid <= 0; fft_last <= 0;
        end else begin
            fft_valid <= 0; fft_last <= 0;
            if (latch_a_en) begin ar_q <= ram_re_q; ai_q <= ram_im_q; end
            if (calc_en) begin
                yr0_q <= yr0; yi0_q <= yi0; yr1_q <= yr1; yi1_q <= yi1;
            end
            if (emit_en) begin
                fft_re <= ram_re_q; fft_im <= ram_im_q; fft_index <= out_index;
                fft_valid <= 1; fft_last <= out_last;
            end
        end
    end
endmodule
`default_nettype wire
