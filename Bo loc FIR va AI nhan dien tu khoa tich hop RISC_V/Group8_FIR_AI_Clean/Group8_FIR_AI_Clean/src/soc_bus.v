module soc_bus #(
    parameter integer WAIT_CYCLES = 0
)(
    input clk,
    input reset,

    input cpu_valid,
    input cpu_write,
    input [31:0] cpu_addr,
    input [31:0] cpu_wdata,
    input [3:0] cpu_byte_en,

    output cpu_ready,
    output cpu_error,
    output reg [31:0] cpu_rdata,

    output [31:0] dev_addr,
    output [31:0] dev_wdata,
    output [3:0] dev_byte_en,

    output dev_read,
    output dev_write,
    output dev_read_first,

    input [31:0] dev_rdata
);

    localparam [2:0]
        S_IDLE     = 0,
        S_DELAY    = 1,
        S_ISSUE    = 2,
        S_CAPTURE  = 3,
        S_RESPONSE = 4;

    localparam integer COUNT_W =
        (WAIT_CYCLES < 2) ? 1 : $clog2(WAIT_CYCLES + 1);

    reg [2:0] state;
    reg [COUNT_W-1:0] wait_count;

    reg req_write;
    reg [31:0] req_addr;
    reg [31:0] req_wdata;
    reg [3:0] req_byte_en;
    reg error_reg;

    wire hit_ram = cpu_addr < 32'h00001000;

    // Cac thanh ghi CPU duoc doc / ghi (da bo UART va luong DSP batch cu)
    wire hit_read_reg =
        (cpu_addr == 32'h10000000) ||       // GPIO_OUT
        (cpu_addr == 32'h10000004) ||       // GPIO_IN
        (cpu_addr == 32'h1000000C) ||       // SW
        (cpu_addr == 32'h10000020) ||       // KEY
        (cpu_addr == 32'h30000000) ||       // VOICE_CTRL
        (cpu_addr == 32'h30000004) ||       // VOICE_STATUS
        (cpu_addr == 32'h30000010);         // VOICE_RGB

    wire hit_write_reg =
        (cpu_addr == 32'h10000000) ||       // GPIO_OUT
        (cpu_addr == 32'h10000008) ||       // SEG cu: chap nhan ghi, khong co ngo ra
        (cpu_addr == 32'h30000000) ||       // VOICE_CTRL
        (cpu_addr == 32'h30000008) ||       // VOICE_ACK
        (cpu_addr == 32'h3000000C) ||       // VOICE_LED
        (cpu_addr == 32'h30000010);         // VOICE_RGB

    wire access_ok =
        hit_ram ||
        (cpu_write
            ? (hit_write_reg && cpu_byte_en == 4'b1111)
            : hit_read_reg);

    assign dev_addr = req_addr;
    assign dev_wdata = req_wdata;
    assign dev_byte_en = req_byte_en;

    assign dev_write =
        !reset &&
        state == S_ISSUE &&
        req_write;

    assign dev_read =
        !reset &&
        !req_write &&
        (state == S_ISSUE || state == S_CAPTURE);

    assign dev_read_first =
        !reset &&
        !req_write &&
        state == S_ISSUE;

    assign cpu_ready =
        !reset && state == S_RESPONSE;

    assign cpu_error =
        cpu_ready && error_reg;

    always @(posedge clk) begin
        if (reset) begin
            state       <= S_IDLE;
            wait_count  <= 0;
            req_write   <= 0;
            req_addr    <= 0;
            req_wdata   <= 0;
            req_byte_en <= 0;
            error_reg   <= 0;
            cpu_rdata   <= 0;
        end else begin
            case (state)
                S_IDLE: begin
                    if (cpu_valid) begin
                        req_write   <= cpu_write;
                        req_addr    <= cpu_addr;
                        req_wdata   <= cpu_wdata;
                        req_byte_en <= cpu_byte_en;
                        cpu_rdata   <= 0;
                        error_reg   <= !access_ok;

                        if (!access_ok)
                            state <= S_RESPONSE;
                        else if (WAIT_CYCLES == 0)
                            state <= S_ISSUE;
                        else begin
                            wait_count <= WAIT_CYCLES;
                            state <= S_DELAY;
                        end
                    end
                end

                S_DELAY: begin
                    if (wait_count <= 1) begin
                        wait_count <= 0;
                        state <= S_ISSUE;
                    end else begin
                        wait_count <= wait_count - 1'b1;
                    end
                end

                S_ISSUE: begin
                    if (req_write) begin
                        state <= S_RESPONSE;
                    end else begin
                        state <= S_CAPTURE;
                    end
                end

                S_CAPTURE: begin
                    cpu_rdata <= dev_rdata;
                    state <= S_RESPONSE;
                end

                S_RESPONSE:
                    state <= S_IDLE;

                default:
                    state <= S_IDLE;
            endcase
        end
    end

endmodule