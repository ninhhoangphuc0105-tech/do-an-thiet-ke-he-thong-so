// ============================================================================
// tb_soc.v - Kiem tra ca SoC: CPU RISC-V chay firmware voice.hex that
//   1. Sau reset: bo loc = BP (2), den RGB = xanh la.
//   2. Bam nut S2: BP -> HP (xanh duong) -> tat (trang) -> LP (do).
//   3. Gia lap khoi AI bao ket qua "five" (ma 5): CPU phai doc, gui sang 6 den (5 den sang), xoa co.
//   4. Doc tin hieu chan den RGB (WS2812), giai ma 24 bit, so voi mau dang dat.
// Mic de im lang (i2s_sd = 0); duong mic -> FIR -> AI da kiem rieng bang tb_voice_pipeline.v.
// ============================================================================
`timescale 1ns/1ps
module tb_soc;
    reg clk = 0, reset = 1;
    always #18.5 clk = ~clk;
    reg  [1:0] key = 2'b00;
    wire [7:0] ledr;
    wire       sck, ws, rgb_pin;
    soc_top #(.CLK_FREQ(27_000_000), .BUS_WAIT_CYCLES(5)) soc (
        .clk(clk), .reset(reset), .KEY(key), .SW(8'h5A), .LEDR(ledr),
        .i2s_sd(1'b0), .i2s_sck(sck), .i2s_ws(ws), .rgb_led(rgb_pin)
    );

    integer errors = 0;
    task check(input cond, input [8*48-1:0] what);
        begin
            if (cond) $display("OK   %0s", what);
            else begin $display("SAI  %0s", what); errors = errors + 1; end
        end
    endtask

    // ---- giai ma WS2812: do do rong xung muc 1 ----
    integer hi = 0, lo = 0, nbits = 0;
    reg [23:0] frame = 0, last_frame = 24'hxxxxxx;
    always @(posedge clk) begin
        if (rgb_pin) begin
            hi <= hi + 1;
            if (lo > 2000) begin nbits <= 0; frame <= 0; end   // het khoang nghi: bat dau khung moi
            lo <= 0;
        end else begin
            if (hi > 0) begin
                frame <= {frame[22:0], hi > 15};
                if (nbits == 23) last_frame <= {frame[22:0], hi > 15};
                nbits <= nbits + 1;
            end
            hi <= 0;
            lo <= lo + 1;
        end
    end
    function [23:0] grb(input [23:0] rgb);
        grb = {rgb[15:8], rgb[23:16], rgb[7:0]};
    endfunction

    task press_s2;
        begin
            @(negedge clk); key[0] = 1'b1; repeat (1500000) @(negedge clk);
            key[0] = 1'b0; repeat (1500000) @(negedge clk);
        end
    endtask

    initial begin
        repeat (20) @(negedge clk);
        reset = 0;
        repeat (300000) @(posedge clk);
        $display("# sau reset: mode=%0d rgb=%06h", soc.voice_uut.mode, soc.voice_uut.rgb);
        check(soc.voice_uut.mode == 2 && soc.voice_uut.rgb == 24'h002000, "khoi dong: BP, den xanh la");
        check(last_frame == grb(24'h002000), "chan den RGB phat dung mau xanh la");

        press_s2;
        check(soc.voice_uut.mode == 3 && soc.voice_uut.rgb == 24'h000020, "bam S2 lan 1: HP, den xanh duong");
        check(last_frame == grb(24'h000020), "chan den RGB phat dung mau xanh duong");
        press_s2;
        check(soc.voice_uut.mode == 0 && soc.voice_uut.rgb == 24'h101010, "bam S2 lan 2: tat loc, den trang");
        press_s2;
        check(soc.voice_uut.mode == 1 && soc.voice_uut.rgb == 24'h200000, "bam S2 lan 3: LP, den do");
        check(last_frame == grb(24'h200000), "chan den RGB phat dung mau do");

        // gia lap AI nhan ra "five"
        @(negedge clk); force soc.voice_uut.cmd = 4'd5;
        @(negedge clk); force soc.voice_uut.cmd_valid = 1'b1;
        @(negedge clk); force soc.voice_uut.cmd_valid = 1'b0;
        release soc.voice_uut.cmd;
        release soc.voice_uut.cmd_valid;
        repeat (20000) @(posedge clk);
        $display("# sau ket qua AI: ledr=%b result_new=%0d", ledr, soc.voice_uut.result_new);
        check(soc.ai_led_active && ledr[5:0] == 6'b011111, "AI -> CPU -> 6 den: 'five' sang 5 den");
        check(soc.voice_uut.result_new == 0, "CPU da xoa co ket qua (ACK)");

        if (errors == 0) $display("TAT CA DAT");
        else $display("CO %0d LOI", errors);
        $finish;
    end
endmodule
