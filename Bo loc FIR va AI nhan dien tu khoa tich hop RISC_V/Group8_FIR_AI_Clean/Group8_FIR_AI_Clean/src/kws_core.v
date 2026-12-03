// ============================================================================
// kws_core.v - Nhan dien lenh giong noi chay hoan toan tren FPGA
// ----------------------------------------------------------------------------
//   mau PCM16 16 kHz -> kws_features (log-mel lien tuc) ---------------> vong dem 64 khung
//                    -> kws_trigger  (co tieng -> chon doan, m0) --req--> nap dau vao:
//        lan 1: doc 49x20 gia tri cua khung m0..m0+48, tim max (= muc dinh "level")
//        lan 2: doc lai, q = clip((v - max + 256) >>> 1, 0, 127) -> bo dem dau vao CNN
//   -> kws_cnn -> ma lenh 0..8
// ============================================================================
`timescale 1ns/1ps
`default_nettype none
module kws_core (
    input  wire               clk,
    input  wire               rst,
    input  wire               s_valid,
    input  wire signed [15:0] s_data,
    output wire               cmd_valid,     // xung khi co ket qua
    output wire [3:0]         cmd,
    output wire               listening,     // bo kich hoat dang nghe thay tieng
    // de kiem chung
    output reg  [15:0]        ev_m0,
    output reg  [9:0]         ev_level,
    output wire               logit_valid,
    output wire [3:0]         logit_idx,
    output wire signed [31:0] logit_val
);
    wire [10:0] rd_addr;
    wire [9:0]  rd_data;
    wire [15:0] m_count;
    kws_features u_feat (
        .clk(clk), .rst(rst), .s_valid(s_valid), .s_data(s_data),
        .rd_addr(rd_addr), .rd_data(rd_data), .m_count(m_count)
    );
    wire        req;
    wire [15:0] req_m0;
    kws_trigger u_trig (
        .clk(clk), .rst(rst), .s_valid(s_valid), .s_data(s_data),
        .req(req), .req_m0(req_m0), .active(listening)
    );

    // ---------------- nap dau vao ----------------
    localparam P_IDLE = 0, P_MAX = 1, P_COPY = 2, P_RUN = 3;
    reg [1:0]  pstate;
    reg [5:0]  fi;              // khung 0..48 trong doan
    reg [4:0]  bi;              // dai 0..19
    reg [9:0]  li;              // chi so tuyen tinh fi*20+bi
    reg        rv, rv_last;     // du lieu doc da co (tre 1 chu ky)
    reg [9:0]  rli;
    reg [9:0]  vmax;
    wire [5:0] frame = ev_m0[5:0] + fi;
    assign rd_addr = {frame, bi};
    wire        cnn_busy, cnn_done;
    reg         cnn_start;
    reg         load_we;
    reg  [9:0]  load_addr;
    reg  [6:0]  load_data;
    wire signed [11:0] qd = $signed({2'b0, rd_data}) - $signed({2'b0, vmax}) + 12'sd256;
    wire signed [11:0] qs = qd >>> 1;
    wire [6:0]  q = qs[11] ? 7'd0 : (qs > 12'sd127 ? 7'd127 : qs[6:0]);
    wire        last_rd = (fi == 6'd48) && (bi == 5'd19);

    reg issuing;                // chu ky nay dang phat 1 dia chi doc
    always @(posedge clk) begin
        cnn_start <= 1'b0;
        load_we   <= 1'b0;
        if (rst) begin
            pstate <= P_IDLE; issuing <= 0; rv <= 0; rv_last <= 0; ev_m0 <= 0; ev_level <= 0;
        end else begin
            rv      <= issuing;
            rv_last <= issuing && last_rd;
            rli     <= li;
            // phat dia chi: (fi, bi) chay tu (0,0) den (48,19)
            if (issuing) begin
                if (last_rd) issuing <= 1'b0;
                else begin
                    li <= li + 1'b1;
                    if (bi == 5'd19) begin bi <= 0; fi <= fi + 1'b1; end
                    else bi <= bi + 1'b1;
                end
            end
            case (pstate)
                P_IDLE: if (req && !cnn_busy) begin           // dang chay CNN thi bo qua yeu cau moi
                    ev_m0 <= req_m0; fi <= 0; bi <= 0; li <= 0; vmax <= 0;
                    issuing <= 1'b1; pstate <= P_MAX;
                end
                P_MAX: if (rv) begin                          // lan 1: tim max
                    if (rd_data > vmax) vmax <= rd_data;
                    if (rv_last) begin
                        ev_level <= (rd_data > vmax) ? rd_data : vmax;
                        fi <= 0; bi <= 0; li <= 0; issuing <= 1'b1; pstate <= P_COPY;
                    end
                end
                P_COPY: if (rv) begin                         // lan 2: chuan hoa, ghi vao CNN
                    load_we <= 1'b1; load_addr <= rli; load_data <= q;
                    if (rv_last) begin cnn_start <= 1'b1; pstate <= P_RUN; end
                end
                P_RUN: if (cnn_done) pstate <= P_IDLE;
                default: pstate <= P_IDLE;
            endcase
        end
    end

    kws_cnn u_cnn (
        .clk(clk), .rst(rst),
        .load_we(load_we), .load_addr(load_addr), .load_data(load_data),
        .start(cnn_start), .level(ev_level),
        .busy(cnn_busy), .done(cnn_done), .cmd(cmd),
        .logit_valid(logit_valid), .logit_idx(logit_idx), .logit_val(logit_val)
    );
    assign cmd_valid = cnn_done;
endmodule
`default_nettype wire
