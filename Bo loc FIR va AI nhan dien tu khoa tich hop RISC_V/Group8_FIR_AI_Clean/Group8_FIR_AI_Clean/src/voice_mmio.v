// ============================================================================
// voice_mmio.v - Khoi giong noi gan vao bus CPU (thay cho offline_audio_bridge.v cua nhom)
// ----------------------------------------------------------------------------
//   mic INMP441 -> audio_frontend (cua nhom: I2S + loc DC + gain) -> voice_pipeline (FIR + AI)
//
// Thanh ghi (dia chi 0x3000_00xx):
//   0x00 VOICE_CTRL   R/W  [1:0] bo loc: 0 = tat, 1 = LP, 2 = BP (mac dinh), 3 = HP
//   0x04 VOICE_STATUS R    [0] co ket qua moi, [1] dang nghe thay tieng, [7:4] ma lenh 0..8
//   0x08 VOICE_ACK    W    ghi bat ky: xoa co "co ket qua moi"
//   0x0C VOICE_LED    W    [3:0] ma lenh 0..8 -> voice_led_controller (6 den)
//   0x10 VOICE_RGB    R/W  [23:0] mau den RGB 0xRRGGBB
// Cau hinh mic giong ban cua nhom: kenh trai, loc DC bat, gain_shift = 3.
// ============================================================================
`timescale 1ns/1ps
`default_nettype none
module voice_mmio #(
    parameter CLK_HZ = 27000000
) (
    input  wire        clk,
    input  wire        reset,
    input  wire [7:0]  addr,
    input  wire [31:0] wdata,
    input  wire        write,
    input  wire        read,
    output reg  [31:0] rdata,
    // mic
    output wire        i2s_sck,
    output wire        i2s_ws,
    input  wire        i2s_sd,
    // toi voice_led_controller (ky tu '0'..'8')
    output reg  [7:0]  led_char,
    output reg         led_char_valid,
    // den RGB
    output wire        rgb_led
);
    // ---------------- thanh ghi ----------------
    reg [1:0]  mode;
    reg        result_new;
    reg [3:0]  result_cmd;
    reg [23:0] rgb;

    // ---------------- mic ----------------
    wire               pcm_valid;
    wire signed [15:0] pcm;
    audio_frontend #(.CLK_HZ(CLK_HZ), .FS_HZ(16000)) frontend_uut (
        .clk(clk), .rst_n(!reset), .en(1'b1), .ch_sel(1'b0),
        .gain_shift(4'd3), .dc_bypass(1'b0), .clr_flags(1'b0),
        .i2s_sck(i2s_sck), .i2s_ws(i2s_ws), .i2s_sd(i2s_sd),
        .out_valid(pcm_valid), .out_ready(1'b1), .out_data(pcm),
        .sample_drop(), .clip_sticky(), .clip()
    );

    // ---------------- FIR + AI ----------------
    wire       cmd_valid, listening;
    wire [3:0] cmd;
    voice_pipeline pipe_uut (
        .clk(clk), .rst(reset), .mode(mode),
        .pcm_valid(pcm_valid), .pcm(pcm),
        .cmd_valid(cmd_valid), .cmd(cmd), .listening(listening),
        .ev_m0(), .ev_level(), .logit_valid(), .logit_idx(), .logit_val()
    );

    // ---------------- den RGB ----------------
    ws2812 #(.CLK_HZ(CLK_HZ)) rgb_uut (.clk(clk), .reset(reset), .rgb(rgb), .dout(rgb_led));

    // ---------------- doc / ghi ----------------
    always @(posedge clk) begin
        led_char_valid <= 1'b0;
        if (reset) begin
            mode <= 2'd2; result_new <= 1'b0; result_cmd <= 4'd8; rgb <= 24'h000000;
            led_char <= 8'd0;
        end else begin
            if (cmd_valid) begin
                result_new <= 1'b1;
                result_cmd <= cmd;
            end
            if (write) begin
                case (addr)
                    8'h00: mode <= wdata[1:0];
                    8'h08: result_new <= 1'b0;
                    8'h0C: begin led_char <= 8'h30 + {4'd0, wdata[3:0]}; led_char_valid <= 1'b1; end
                    8'h10: rgb <= wdata[23:0];
                    default: ;
                endcase
            end
        end
    end

    always @(*) begin
        case (addr)
            8'h00:   rdata = {30'd0, mode};
            8'h04:   rdata = {24'd0, result_cmd, 2'b00, listening, result_new};
            8'h10:   rdata = {8'd0, rgb};
            default: rdata = 32'd0;
        endcase
    end
endmodule
`default_nettype wire
