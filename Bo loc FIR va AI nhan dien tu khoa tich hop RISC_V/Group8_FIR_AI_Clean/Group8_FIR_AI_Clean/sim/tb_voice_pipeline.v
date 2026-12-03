// Testbench: cap mau PCM tu file vao voice_pipeline (FIR cua nhom + AI), in diem so va ket qua
// de 6_export_fpga.py so voi Python.  MODE: 0 tat loc, 1 LP, 2 BP, 3 HP.
`timescale 1ns/1ps
module tb_voice_pipeline;
    reg clk = 0, rst = 1;
    always #18.5 clk = ~clk;
    reg  [15:0] mem [0:`N_SAMPLES-1];
    reg         pcm_valid = 0;
    reg  signed [15:0] pcm = 0;
    wire        cmd_valid, listening, logit_valid;
    wire [3:0]  cmd, logit_idx;
    wire [15:0] ev_m0;
    wire [9:0]  ev_level;
    wire signed [31:0] logit_val;
    voice_pipeline dut (
        .clk(clk), .rst(rst), .mode(2'd`MODE), .pcm_valid(pcm_valid), .pcm(pcm),
        .cmd_valid(cmd_valid), .cmd(cmd), .listening(listening),
        .ev_m0(ev_m0), .ev_level(ev_level),
        .logit_valid(logit_valid), .logit_idx(logit_idx), .logit_val(logit_val)
    );
    always @(posedge clk) begin
        if (logit_valid) $display("L %0d %0d", logit_idx, logit_val);
        if (cmd_valid)   $display("E %0d %0d %0d", ev_m0, ev_level, cmd);
    end
    integer n, k;
    initial begin
        $readmemh(`STREAM_FILE, mem);
        repeat (10) @(posedge clk);
        rst = 0;
        repeat (10) @(posedge clk);
        for (n = 0; n < `N_SAMPLES; n = n + 1) begin
            @(posedge clk);
            pcm_valid <= 1; pcm <= mem[n];
            @(posedge clk);
            pcm_valid <= 0;
            for (k = 0; k < `CPS - 2; k = k + 1) @(posedge clk);
            if (n % 16000 == 0) $display("# %0d giay", n / 16000);
        end
        repeat (400000) @(posedge clk);
        $display("# xong");
        $finish;
    end
endmodule
