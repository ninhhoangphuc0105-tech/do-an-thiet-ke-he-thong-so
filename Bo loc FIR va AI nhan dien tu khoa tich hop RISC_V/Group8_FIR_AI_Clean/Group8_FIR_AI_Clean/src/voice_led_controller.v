// Reuses the effects from the user's AI_LED_FPGA/voice_led_top.v.
// Shares the SoC UART decoder: no second UART or serial connection.
module voice_led_controller #(
    parameter integer STEP_TICKS = 3780000
)(
    input wire clk,
    input wire reset,
    input wire [7:0] rx_data,
    input wire rx_valid,
    output reg active,
    output reg [5:0] led_on
);
    reg [3:0] command;
    reg [31:0] step_counter;
    reg [2:0] phase;
    always @(posedge clk) begin
        if (reset) begin
            active <= 1'b0;
            command <= 4'd8;
            step_counter <= 0;
            phase <= 0;
        end else if (rx_valid && rx_data >= "0" && rx_data <= "8") begin
            active <= 1'b1;
            command <= rx_data - "0";
            step_counter <= 0;
            phase <= 0;
        end else if (rx_valid && (rx_data == "r" || rx_data == "g" || rx_data == "j")) begin
            // Show original CPU capture/error status during the next recording.
            active <= 1'b0;
        end else if (step_counter >= STEP_TICKS - 1) begin
            step_counter <= 0;
            phase <= phase == 5 ? 0 : phase + 1'b1;
        end else step_counter <= step_counter + 1'b1;
    end
    always @(*) begin
        case (command)
            0: led_on = 6'b000000;
            1: led_on = 6'b000001;
            2: led_on = 6'b000011;
            3: led_on = 6'b000111;
            4: led_on = 6'b001111;
            5: led_on = 6'b011111;
            6: led_on = 6'b111111;
            7: led_on = 6'b000001 << phase;
            8: case (phase)
                0: led_on = 6'b001100;
                1: led_on = 6'b011110;
                2: led_on = 6'b111111;
                3: led_on = 6'b011110;
                4: led_on = 6'b001100;
                default: led_on = 6'b000000;
            endcase
            default: led_on = 0;
        endcase
    end
endmodule
