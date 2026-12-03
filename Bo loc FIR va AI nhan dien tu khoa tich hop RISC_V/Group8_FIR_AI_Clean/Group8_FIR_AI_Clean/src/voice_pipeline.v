// ============================================================================
// voice_pipeline.v - Mau PCM -> FIR cua nhom (tuy chon) -> AI nhan dien (kws_core)
// ----------------------------------------------------------------------------
//   mode = 0: khong loc       mode = 1: FIR thong thap (LP)
//   mode = 2: FIR thong dai (BP, mac dinh nhu ban cua nhom)       mode = 3: FIR thong cao (HP)
// FIR la fir_accelerator.v cua nhom (63 tap, 3 bank), giu lich su lien tuc giua cac mau.
// Moi lan doi mode: xoa FIR va AI ve trang thai ban dau (bo dem, nen on, ...) de khong tron am cu va moi.
// ============================================================================
`timescale 1ns/1ps
`default_nettype none
module voice_pipeline (
    input  wire               clk,
    input  wire               rst,
    input  wire [1:0]         mode,
    input  wire               pcm_valid,
    input  wire signed [15:0] pcm,
    output wire               cmd_valid,
    output wire [3:0]         cmd,
    output wire               listening,
    // de kiem chung
    output wire [15:0]        ev_m0,
    output wire [9:0]         ev_level,
    output wire               logit_valid,
    output wire [3:0]         logit_idx,
    output wire signed [31:0] logit_val
);
`include "soc_paths.vh"

    // doi mode -> xung reset
    reg [1:0] mode_q;
    reg       mode_rst;
    always @(posedge clk) begin
        mode_q   <= mode;
        mode_rst <= rst || (mode != mode_q);
    end
    wire core_rst = rst || mode_rst;

    // FIR cua nhom: filter_select 0 = LP, 1 = BP, 2 = HP
    wire               fir_valid;
    wire signed [15:0] fir_data;
    fir_accelerator #(.LP_FILE(`FIR_LP_FILE), .BP_FILE(`FIR_BP_FILE), .HP_FILE(`FIR_HP_FILE)) u_fir (
        .clk(clk), .rst(core_rst),
        .in_valid(pcm_valid && mode != 2'd0), .in_ready(),
        .in_data(pcm), .filter_select(mode - 2'd1),
        .busy(), .out_valid(fir_valid), .out_data(fir_data)
    );

    wire               s_valid = (mode == 2'd0) ? pcm_valid : fir_valid;
    wire signed [15:0] s_data  = (mode == 2'd0) ? pcm : fir_data;

    kws_core u_kws (
        .clk(clk), .rst(core_rst), .s_valid(s_valid), .s_data(s_data),
        .cmd_valid(cmd_valid), .cmd(cmd), .listening(listening),
        .ev_m0(ev_m0), .ev_level(ev_level),
        .logit_valid(logit_valid), .logit_idx(logit_idx), .logit_val(logit_val)
    );
endmodule
`default_nettype wire
