// ============================================================================
// soc_top.v - SoC RISC-V nhan dien lenh giong noi (sua tu soc_top.v cua nhom)
// ----------------------------------------------------------------------------
// GIU NGUYEN: CPU RV32I, soc_bus, Instr_Memory, Data_RAM, GPIO, voice_led_controller.
// BO      : UART, audio_live_stream (thu ve may tinh), offline_audio_bridge + dsp_batch_* (luong batch cho web),
//           accel_stub (khoi gia).
// THEM    : voice_mmio = mic -> FIR (cua nhom) -> AI nhan dien tren FPGA, kem den RGB va nut chon bo loc.
//
// Ban do dia chi (CPU):
//   0x1000_0000 GPIO_OUT   (R/W) den, dung khi AI chua co ket qua
//   0x1000_0004 GPIO_IN    (R)   SW
//   0x1000_0008 SEG        (W)   dia chi cu: chap nhan ghi, khong dieu khien ngo ra
//   0x1000_000C SW         (R)
//   0x1000_0020 KEY        (R)   bit0 = nut S2 (1 = dang bam)
//   0x3000_0000 VOICE_*    xem voice_mmio.v
// ============================================================================
module soc_top #(
    parameter CLK_FREQ = 27_000_000,
    parameter integer BUS_WAIT_CYCLES = 0
)(
    input wire clk,
    input wire reset,

    input wire [1:0] KEY,
    input wire [7:0] SW,
    output wire [7:0] LEDR,

    input wire i2s_sd,
    output wire i2s_sck, i2s_ws,

    output wire rgb_led // den RGB WS2812 tren mach
);
`include "soc_paths.vh"

    // =========================================================
    // CPU va bus
    // =========================================================

    wire [31:0] imem_addr;
    wire [31:0] instruction;

    wire cpu_valid;
    wire cpu_write;
    wire cpu_ready;
    wire cpu_error;

    wire [31:0] cpu_addr;
    wire [31:0] cpu_wdata;
    wire [31:0] cpu_rdata;
    wire [3:0] cpu_byte_en;

    wire [31:0] d_addr;
    wire [31:0] d_wdata;
    wire [31:0] d_rdata;
    wire [3:0] d_byte_en;

    wire d_read;
    wire d_write;
    wire d_read_first;

    rv32i_cpu cpu_uut (
        .clk(clk),
        .reset(reset),

        .imem_addr(imem_addr),
        .instruction(instruction),

        .d_valid(cpu_valid),
        .d_write(cpu_write),
        .d_addr(cpu_addr),
        .d_wdata(cpu_wdata),
        .d_byte_en(cpu_byte_en),

        .d_ready(cpu_ready),
        .d_error(cpu_error),
        .d_rdata(cpu_rdata)
    );

    soc_bus #(
        .WAIT_CYCLES(BUS_WAIT_CYCLES)
    ) bus_uut (
        .clk(clk),
        .reset(reset),

        .cpu_valid(cpu_valid),
        .cpu_write(cpu_write),
        .cpu_addr(cpu_addr),
        .cpu_wdata(cpu_wdata),
        .cpu_byte_en(cpu_byte_en),

        .cpu_ready(cpu_ready),
        .cpu_error(cpu_error),
        .cpu_rdata(cpu_rdata),

        .dev_addr(d_addr),
        .dev_wdata(d_wdata),
        .dev_byte_en(d_byte_en),

        .dev_read(d_read),
        .dev_write(d_write),
        .dev_read_first(d_read_first),

        .dev_rdata(d_rdata)
    );

    Instr_Memory #(.FIRMWARE_FILE(`FW_HEX)) IM_uut (
        .clk(clk),
        .addr(imem_addr),
        .instruction(instruction)
    );

    // =========================================================
    // Giai ma dia chi
    // =========================================================

    localparam [31:0]
        GPIO_OUT_ADDR    = 32'h1000_0000,
        GPIO_IN_ADDR     = 32'h1000_0004,
        SEG_ADDR         = 32'h1000_0008,
        SW_ADDR          = 32'h1000_000C,
        KEY_ADDR         = 32'h1000_0020;

    wire is_key   = (d_addr == KEY_ADDR);
    wire is_sw    = (d_addr == SW_ADDR);
    wire is_gpio  = (d_addr == GPIO_OUT_ADDR) || (d_addr == GPIO_IN_ADDR);
    // Khong cho giao dich ghi SEG cu di vao RAM.
    wire is_legacy_seg = (d_addr == SEG_ADDR);
    wire is_voice = (d_addr[31:8] == 24'h300000);

    wire is_io = is_gpio || is_legacy_seg || is_sw || is_key || is_voice;

    // =========================================================
    // RAM du lieu
    // =========================================================

    wire [31:0] ram_data;

    Data_RAM #(.FIRMWARE_FILE(`FW_HEX)) DR_uut (
        .clk(clk),
        .addr(d_addr),
        .wr_data(d_wdata),
        .byte_en(d_byte_en),
        .read_en(d_read && !is_io),
        .write_en(d_write && !is_io),
        .rd_data(ram_data)
    );

    // =========================================================
    // GPIO, LED
    // =========================================================

    wire [31:0] gpio_data;
    wire [7:0] led_gpio;
    reg [7:0] led_reg;

    GPIO GPIO_uut (
        .clk(clk),
        .reset(reset),

        .addr(d_addr),
        .wr_data(d_wdata),
        .write_en(d_write && is_gpio),
        .read_en(d_read && is_gpio),

        .rd_data(gpio_data),
        .gpio_in(SW),
        .gpio_out(led_gpio)
    );

    always @(posedge clk or posedge reset) begin
        if (reset)
            led_reg <= 8'd0;
        else
            led_reg <= led_gpio;
    end

    // Den theo ket qua AI: CPU ghi ma lenh 0..8 vao VOICE_LED, voice_mmio dua sang day
    // duoi dang ky tu '0'..'8' (giong nhu truoc kia nhan tu UART).
    wire [7:0] ai_rx_data;
    wire ai_rx_valid, ai_led_active;
    wire [5:0] ai_led_on;
    voice_led_controller ai_led_uut (
        .clk(clk), .reset(reset), .rx_data(ai_rx_data), .rx_valid(ai_rx_valid),
        .active(ai_led_active), .led_on(ai_led_on)
    );
    assign LEDR = ai_led_active ? {2'b00, ai_led_on} : led_reg;

    // =========================================================
    // Mic -> FIR -> AI nhan dien, den RGB
    // =========================================================

    wire [31:0] voice_rdata;
    voice_mmio #(.CLK_HZ(CLK_FREQ)) voice_uut (
        .clk(clk), .reset(reset),
        .addr(d_addr[7:0]), .wdata(d_wdata),
        .write(d_write && is_voice), .read(d_read && is_voice),
        .rdata(voice_rdata),
        .i2s_sck(i2s_sck), .i2s_ws(i2s_ws), .i2s_sd(i2s_sd),
        .led_char(ai_rx_data), .led_char_valid(ai_rx_valid),
        .rgb_led(rgb_led)
    );

    // =========================================================
    // Du lieu doc ve CPU
    // =========================================================

    assign d_rdata =
        is_voice ? voice_rdata :
        is_gpio  ? gpio_data :
        is_sw    ? {24'd0, SW} :
        is_key   ? {30'd0, KEY} :
        ram_data;

endmodule
