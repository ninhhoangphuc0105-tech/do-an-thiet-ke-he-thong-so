// Sinh tu dong boi 6_export_fpga.py tu export/user/ - KHONG sua tay
`ifndef KWS_PARAMS_DEFINES
`define KWS_PARAMS_DEFINES
`define KWS_W_FILE "rom/weights.mem"
`define KWS_B_FILE "rom/bias.mem"
`define KWS_MELSEG_FILE "rom/mel_seg.mem"
`define KWS_MELU_FILE "rom/mel_u.mem"
`define KWS_LOGLUT_FILE "rom/log_lut.mem"
`define KWS_COS_FILE "rom/twiddle_cos.hex"
`define KWS_SIN_FILE "rom/twiddle_sin.hex"
`endif
localparam N_CONV = 4;
localparam W_TOTAL = 19104;
localparam B_TOTAL = 177;
localparam MARGIN = 2371;
localparam LEVEL_MIN = 208;
function [7:0] l_c; input [2:0] l; case (l)
    0: l_c = 20;
    1: l_c = 24;
    2: l_c = 32;
    3: l_c = 48;
    4: l_c = 64;
    default: l_c = 0; endcase endfunction
function [7:0] l_k; input [2:0] l; case (l)
    0: l_k = 5;
    1: l_k = 3;
    2: l_k = 3;
    3: l_k = 3;
    4: l_k = 1;
    default: l_k = 0; endcase endfunction
function [7:0] l_o; input [2:0] l; case (l)
    0: l_o = 24;
    1: l_o = 32;
    2: l_o = 48;
    3: l_o = 64;
    4: l_o = 9;
    default: l_o = 0; endcase endfunction
function [7:0] l_s; input [2:0] l; case (l)
    0: l_s = 2;
    1: l_s = 2;
    2: l_s = 1;
    3: l_s = 1;
    4: l_s = 1;
    default: l_s = 0; endcase endfunction
function [7:0] l_to; input [2:0] l; case (l)
    0: l_to = 23;
    1: l_to = 11;
    2: l_to = 9;
    3: l_to = 7;
    4: l_to = 1;
    default: l_to = 0; endcase endfunction
function [4:0] l_sh; input [2:0] l; case (l)
    0: l_sh = 7;
    1: l_sh = 6;
    2: l_sh = 7;
    3: l_sh = 6;
    4: l_sh = 1;
    default: l_sh = 0; endcase endfunction
function [15:0] l_wb; input [2:0] l; case (l)
    0: l_wb = 0;
    1: l_wb = 2400;
    2: l_wb = 4704;
    3: l_wb = 9312;
    4: l_wb = 18528;
    default: l_wb = 0; endcase endfunction
function [7:0] l_bb; input [2:0] l; case (l)
    0: l_bb = 0;
    1: l_bb = 24;
    2: l_bb = 56;
    3: l_bb = 104;
    4: l_bb = 168;
    default: l_bb = 0; endcase endfunction
