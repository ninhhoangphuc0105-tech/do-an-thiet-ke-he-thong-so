`timescale 1ns/1ps
`default_nettype none
// Chuc nang: FFT 512 DIT, 400 input + 112 zero, 9*256 butterfly.
// Port: clk/rst dong bo active-high; start khi idle; in_valid/in_ready;
// busy; mem_addr unsigned9; load/pad/read/write enable; chot A/ket qua;
// twiddle_index unsigned8, out_index unsigned9, out_last, emit_en.
// HALF_SPECTRUM=0:512 bins; =1:257 bins. Khong doi kich thuoc FFT.
// Moi butterfly: READ_A,READ_B,CALC,WRITE_A,WRITE_B = 5 cycles.
// Tu canh nhan input399: bin0 tai +11634 cycles;
// bin cuoi tai +12656 (full) / +12146 (half). Output cach nhau 2 cycles.
module fft_controller #(
    parameter HALF_SPECTRUM = 0
) (
    input wire clk, rst, start, in_valid,
    output wire in_ready, busy,
    output reg [8:0] mem_addr,
    output wire load_en, pad_en, read_en, write_a_en, write_b_en,
    output wire latch_a_en, calc_en, twiddle_en, emit_en,
    output wire [7:0] twiddle_index,
    output reg [8:0] out_index,
    output wire out_last
);
    localparam [3:0] IDLE=0, LOAD=1, PAD=2, READ_A=3, READ_B=4,
                     CALC=5, WRITE_A=6, WRITE_B=7, OUT_READ=8, OUT_EMIT=9;
    localparam [8:0] LAST_BIN = HALF_SPECTRUM ? 9'd256 : 9'd511;
    reg [3:0] state;
    reg [8:0] input_index, pad_index, lane, half_size;
    reg [9:0] group_base;
    reg [3:0] stage_index;
    wire [9:0] size, address_a, address_b, next_base;
    wire [8:0] twiddle_calc;

    assign size = {1'b0, half_size} << 1;
    assign address_a = group_base + {1'b0, lane};
    assign address_b = address_a + {1'b0, half_size};
    assign next_base = group_base + size;
    assign twiddle_calc = lane << (4'd8 - stage_index);
    assign twiddle_index = twiddle_calc[7:0];
    assign in_ready = !rst && (state == LOAD);
    assign busy = !rst && (state != IDLE);
    assign load_en = in_ready && in_valid;
    assign pad_en = !rst && (state == PAD);
    assign read_en = !rst && ((state == READ_A) || (state == READ_B) ||
                             (state == OUT_READ));
    assign write_a_en = !rst && (state == WRITE_A);
    assign write_b_en = !rst && (state == WRITE_B);
    assign latch_a_en = !rst && (state == READ_B);
    assign calc_en = !rst && (state == CALC);
    assign twiddle_en = !rst && (state == READ_A);
    assign emit_en = !rst && (state == OUT_EMIT);
    assign out_last = (out_index == LAST_BIN);

    function [8:0] reverse9;
        input [8:0] value;
        integer b;
        begin
            for (b=0; b<9; b=b+1) reverse9[b] = value[8-b];
        end
    endfunction

    always @* begin
        mem_addr = 9'd0;
        case (state)
            LOAD: mem_addr = reverse9(input_index);
            PAD: mem_addr = reverse9(pad_index);
            READ_A, WRITE_A: mem_addr = address_a[8:0];
            READ_B, WRITE_B: mem_addr = address_b[8:0];
            OUT_READ: mem_addr = out_index;
            default: mem_addr = 9'd0;
        endcase
    end

    always @(posedge clk) begin
        if (rst) begin
            state <= IDLE;
            input_index <= 0; pad_index <= 9'd400;
            lane <= 0; half_size <= 1; group_base <= 0;
            stage_index <= 0; out_index <= 0;
        end else begin
            case (state)
                IDLE: if (start) begin
                    input_index <= 0; pad_index <= 9'd400;
                    lane <= 0; half_size <= 1; group_base <= 0;
                    stage_index <= 0; out_index <= 0;
                    state <= LOAD;
                end
                LOAD: if (load_en) begin
                    if (input_index == 9'd399) state <= PAD;
                    else input_index <= input_index + 9'd1;
                end
                PAD: begin
                    if (pad_index == 9'd511) state <= READ_A;
                    else pad_index <= pad_index + 9'd1;
                end
                READ_A: state <= READ_B;
                READ_B: state <= CALC;
                CALC: state <= WRITE_A;
                WRITE_A: state <= WRITE_B;
                WRITE_B: begin
                    state <= READ_A;
                    if (lane + 9'd1 < half_size) lane <= lane + 9'd1;
                    else begin
                        lane <= 0;
                        if (next_base < 10'd512) group_base <= next_base;
                        else begin
                            group_base <= 0;
                            if (stage_index == 4'd8) state <= OUT_READ;
                            else begin
                                stage_index <= stage_index + 4'd1;
                                half_size <= half_size << 1;
                            end
                        end
                    end
                end
                OUT_READ: state <= OUT_EMIT;
                OUT_EMIT: begin
                    if (out_last) state <= IDLE;
                    else begin
                        out_index <= out_index + 9'd1;
                        state <= OUT_READ;
                    end
                end
                default: state <= IDLE;
            endcase
        end
    end
endmodule
`default_nettype wire
