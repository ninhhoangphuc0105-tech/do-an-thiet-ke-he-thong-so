`timescale 1ns/1ps
`default_nettype none
// Chuc nang: 3 ROM FIR, moi bank 63 he so signed Q1.15.
// Port: clk, en doc; bank[1:0], tap_index[5:0]; coeff signed[15:0].
// Latency: 1 canh len khi en=1; en=0 giu output. Khong reset ROM.
// Bank 0=LP, 1=BP, 2=HP; bank 3 dung LP. Dia chi 63 tra ve 0.
// Comment dung tieng Viet khong dau de tuong thich ModelSim cu.
module fir_coeff_rom #(
    parameter LP_FILE = "rom/coeff_lp.hex",
    parameter BP_FILE = "rom/coeff_bp.hex",
    parameter HP_FILE = "rom/coeff_hp.hex"
) (
    input  wire              clk,
    input  wire              en,
    input  wire [1:0]        bank,
    input  wire [5:0]        tap_index,
    output reg signed [15:0] coeff
);
    reg signed [15:0] rom_lp [0:62];
    reg signed [15:0] rom_bp [0:62];
    reg signed [15:0] rom_hp [0:62];

    // Khoi tao ROM duoc tong hop; khong co delay hay file I/O runtime.
    initial begin
        $readmemh(LP_FILE, rom_lp);
        $readmemh(BP_FILE, rom_bp);
        $readmemh(HP_FILE, rom_hp);
    end

    always @(posedge clk) begin
        if (en) begin
            if (tap_index < 6'd63) begin
                case (bank)
                    2'd1: coeff <= rom_bp[tap_index];
                    2'd2: coeff <= rom_hp[tap_index];
                    default: coeff <= rom_lp[tap_index];
                endcase
            end else begin
                coeff <= 16'sd0;
            end
        end
    end
endmodule
`default_nettype wire
