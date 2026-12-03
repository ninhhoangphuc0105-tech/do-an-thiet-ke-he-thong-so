module Instr_Memory #(
    parameter FIRMWARE_FILE = "firmware/voice.hex"
)(
    input wire clk,
    input wire [31:0] addr,
    output reg [31:0] instruction
);

    reg [31:0] mem [0:1023];

    initial begin
        $readmemh(FIRMWARE_FILE, mem);
    end

    always @(posedge clk) begin
        instruction <= mem[addr[11:2]];
    end

endmodule