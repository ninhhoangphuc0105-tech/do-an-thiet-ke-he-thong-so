module tang20k_top (
    input wire sys_clk,
    input wire reset_n,
    input wire key_s2,              // nut S2: doi bo loc FIR (1 = dang bam)
    output wire rgb_led,            // den RGB WS2812 tren mach
    output wire [5:0] led_n,
    output wire i2s_sck, i2s_ws,
    input wire i2s_sd
);
    // Power-on reset: about 2.43 ms at 27 MHz.
    reg [15:0] por_count = 16'd0;
    always @(posedge sys_clk) begin
        if (!(&por_count)) por_count <= por_count + 1'b1;
    end

    // Button reset: asynchronous assertion, synchronous release.
    reg [1:0] reset_pipe = 2'b11;
    always @(posedge sys_clk or posedge reset_n) begin
        if (reset_n) reset_pipe <= 2'b11;
        else reset_pipe <= {reset_pipe[0], 1'b0};
    end
    wire reset = !(&por_count) || reset_pipe[1];

    // dong bo nut S2 vao mien clock (2 flip-flop)
    reg [1:0] key_sync = 2'b00;
    always @(posedge sys_clk) key_sync <= {key_sync[0], key_s2};

    wire [7:0] led_value;
    soc_top #(
        .CLK_FREQ(27_000_000),
        .BUS_WAIT_CYCLES(5)
    ) soc_uut (
        .clk(sys_clk), .reset(reset),
        .KEY({1'b0, key_sync[1]}), .SW(8'h5A), .LEDR(led_value),
        .i2s_sck(i2s_sck), .i2s_ws(i2s_ws), .i2s_sd(i2s_sd),
        .rgb_led(rgb_led)
    );
    // Board LEDs are active low; show lower six GPIO bits.
    assign led_n = ~led_value[5:0];
endmodule
