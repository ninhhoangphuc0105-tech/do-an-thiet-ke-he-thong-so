`timescale 1ns/1ps
`default_nettype none
// Chuc nang: FSM FIR 63 tap, ROM dong bo va 1 MAC dung lai.
// Port: clk, rst dong bo active-high, in_valid; in_ready, busy;
//       accept, fetch_en, mac_en, emit_en; tap_index unsigned[5:0].
// Nhan mau tai E0: in_valid && in_ready. FETCH/MAC lap 63 lan.
// emit_en duoc datapath lay tai E127: output valid sau canh E127.
// Latency 127 chu ky; khoang cach nhan mau toi thieu 128 chu ky.
module fir_controller (
    input  wire       clk,
    input  wire       rst,
    input  wire       in_valid,
    output wire       in_ready,
    output wire       busy,
    output wire       accept,
    output wire       fetch_en,
    output wire       mac_en,
    output wire       emit_en,
    output reg [5:0] tap_index
);
    localparam [1:0] IDLE = 2'd0, FETCH = 2'd1,
                     MAC = 2'd2, EMIT = 2'd3;
    reg [1:0] state;

    assign in_ready = !rst && (state == IDLE);
    assign busy = !rst && (state != IDLE);
    assign accept = in_valid && in_ready;
    assign fetch_en = !rst && (state == FETCH);
    assign mac_en = !rst && (state == MAC);
    assign emit_en = !rst && (state == EMIT);

    always @(posedge clk) begin
        if (rst) begin
            state <= IDLE;
            tap_index <= 6'd0;
        end else begin
            case (state)
                IDLE: begin
                    if (accept) begin
                        tap_index <= 6'd0;
                        state <= FETCH;
                    end
                end
                FETCH: state <= MAC;
                MAC: begin
                    if (tap_index == 6'd62) begin
                        state <= EMIT;
                    end else begin
                        tap_index <= tap_index + 6'd1;
                        state <= FETCH;
                    end
                end
                EMIT: state <= IDLE;
                default: begin
                    state <= IDLE;
                    tap_index <= 6'd0;
                end
            endcase
        end
    end
endmodule
`default_nettype wire
