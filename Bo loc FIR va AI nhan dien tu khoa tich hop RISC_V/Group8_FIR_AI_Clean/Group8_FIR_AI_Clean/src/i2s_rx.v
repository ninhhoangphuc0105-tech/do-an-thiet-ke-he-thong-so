// ============================================================================
// i2s_rx.v  -  I2S master receiver cho microphone INMP441 (hoac tuong tu)
// ----------------------------------------------------------------------------
// Do an TKHTS nhom 8 - SoC RISC-V nhan dien giong noi tren Tang Nano 20K
// Khoi thu am: Audio input + preprocessing + frame buffer
//
// Chuc nang:
//   * FPGA la MASTER: tu sinh SCK (BCLK) va WS (LRCLK) cho mic.
//   * 1 khung I2S = 64 chu ky SCK (32 bit kenh trai + 32 bit kenh phai).
//   * SCK sinh bang bo chia PHAN SO (NCO / accumulator) de fs CHINH XAC:
//       moi chu ky clk: acc += 128*FS_HZ; khi acc >= CLK_HZ -> dao SCK, acc -= CLK_HZ
//       -> f_SCK trung binh = 64*FS_HZ, fs = FS_HZ dung tuyet doi (khong can PLL).
//       Vi du clk 27 MHz, FS_HZ = 16000 -> SCK = 1.024 MHz, moi nua chu ky
//       SCK dai 13 hoac 14 chu ky clk (jitter 37 ns, mic INMP441 chap nhan).
//   * Mic doi SD o canh XUONG cua SCK, FPGA lay mau SD o canh LEN.
//   * Chuan I2S: MSB tre 1 chu ky SCK sau khi WS doi muc.
//       canh len thu 0 sau khi WS doi = bit tre (bo qua)
//       canh len thu 1..24             = bit 23 (MSB) .. bit 0 (LSB)
//   * Chon kenh bang chan ch_sel (0 = trai / WS=0, 1 = phai / WS=1).
//     INMP441: chan L/R noi GND -> kenh trai, noi VDD -> kenh phai.
//
// Toan bo logic chay o MOT mien clock (clk he thong). SCK chi la tin hieu
// ra, KHONG dung lam clock -> tranh loi CDC, chi can FIFO dong bo phia sau.
//
// Dau ra:
//   pcm_valid : xung 1 chu ky clk khi co mau moi
//   pcm_raw   : mau 24 bit co dau (nguyen ban tu mic)
//   pcm_data  : mau 16 bit co dau = pcm_raw[23:8] (dinh dang Q1.15)
// ============================================================================
module i2s_rx #(
    parameter CLK_HZ    = 27000000,  // tan so clk he thong
    parameter FS_HZ     = 16000,     // tan so lay mau mong muon (CLK_HZ >= 512*FS_HZ)
    parameter DATA_BITS = 24    // so bit du lieu cua mic (INMP441: 24), 16..31
)(
    input  wire        clk,
    input  wire        rst_n,      // reset muc thap, dong bo
    input  wire        en,         // 1 = chay, 0 = dung SCK/WS
    input  wire        ch_sel,     // 0 = kenh trai, 1 = kenh phai

    // Giao tiep voi microphone
    output reg         i2s_sck,    // BCLK  -> mic SCK
    output reg         i2s_ws,     // LRCLK -> mic WS
    input  wire        i2s_sd,     // du lieu tu mic SD

    // Dau ra PCM
    output reg                        pcm_valid,
    output reg  signed [DATA_BITS-1:0] pcm_raw,
    output wire signed [15:0]          pcm_data
);

    // ------------------------------------------------------------------
    // 1. Dong bo hoa tin hieu SD vao mien clk (2 flip-flop)
    //    SD on dinh trong ca nua chu ky SCK (>= 13 chu ky clk) nen
    //    tre 2 chu ky clk khong anh huong.
    // ------------------------------------------------------------------
    reg sd_meta, sd_sync;
    always @(posedge clk) begin
        sd_meta <= i2s_sd;
        sd_sync <= sd_meta;
    end

    // ------------------------------------------------------------------
    // 2. Bo chia clock sinh SCK + xung bao canh len/xuong
    // ------------------------------------------------------------------
    localparam [31:0] NCO_INC = 128 * FS_HZ;   // 2 lan dao SCK / bit x 64 bit / mau
    localparam [31:0] NCO_MOD = CLK_HZ;

    reg  [31:0] acc;
    wire [32:0] acc_sum  = acc + NCO_INC;
    wire [32:0] acc_wrap = acc_sum - NCO_MOD;
    wire        tick     = (acc_sum >= NCO_MOD);   // het nua chu ky SCK
    wire        sck_rise = tick & ~i2s_sck;        // SCK sap len 1
    wire        sck_fall = tick &  i2s_sck;        // SCK sap xuong 0

    // bit_cnt: vi tri bit trong khung 64 bit, tang o canh xuong SCK
    //   bit_cnt[5]   = WS  (0: kenh trai, 1: kenh phai)
    //   bit_cnt[4:0] = vi tri bit trong nua khung (0..31)
    reg [5:0] bit_cnt;
    wire [5:0] bit_cnt_nxt = bit_cnt + 6'd1;

    always @(posedge clk) begin
        if (!rst_n || !en) begin
            acc     <= 32'd0;
            i2s_sck <= 1'b0;
            i2s_ws  <= 1'b1;          // bat dau o kenh phai ->
            bit_cnt <= 6'd63;         // canh xuong dau tien chuyen sang kenh trai
        end else begin
            acc     <= tick ? acc_wrap[31:0] : acc_sum[31:0];
            if (tick)
                i2s_sck <= ~i2s_sck;
            if (sck_fall) begin       // WS doi o canh xuong SCK
                bit_cnt <= bit_cnt_nxt;
                i2s_ws  <= bit_cnt_nxt[5];
            end
        end
    end

    // ------------------------------------------------------------------
    // 3. Thanh ghi dich: lay mau SD o canh len SCK, kenh duoc chon
    //    Canh len co bit_cnt[4:0] = k lay bit (DATA_BITS - k) cua mau
    //    -> k = 1 la MSB, k = DATA_BITS la LSB.
    // ------------------------------------------------------------------
    wire [4:0] slot_bit = bit_cnt[4:0];
    wire       my_chan  = (bit_cnt[5] == ch_sel);
    wire       data_bit = (slot_bit >= 5'd1) && (slot_bit <= DATA_BITS);
    wire       last_bit = (slot_bit == DATA_BITS);

    reg [DATA_BITS-1:0] shreg;

    always @(posedge clk) begin
        if (!rst_n || !en) begin
            shreg     <= {DATA_BITS{1'b0}};
            pcm_raw   <= {DATA_BITS{1'b0}};
            pcm_valid <= 1'b0;
        end else begin
            pcm_valid <= 1'b0;
            if (sck_rise && my_chan && data_bit) begin
                shreg <= {shreg[DATA_BITS-2:0], sd_sync};
                if (last_bit) begin
                    pcm_raw   <= {shreg[DATA_BITS-2:0], sd_sync};
                    pcm_valid <= 1'b1;
                end
            end
        end
    end

    // 16 bit co dau (lay 16 bit cao). Chinh do loi (gain) se lam o
    // khoi normalization.v phia sau, dung pcm_raw neu can do phan giai cao.
    assign pcm_data = pcm_raw[DATA_BITS-1 -: 16];

endmodule
