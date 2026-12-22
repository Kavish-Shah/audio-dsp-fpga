// Day 1 blinky for the Tang Nano 20K.
// Purpose: prove the whole loop works (simulate -> synthesize -> flash -> run)
// before any real design goes on the board.
//
// A single lit LED walks across the 6 onboard LEDs, STEP_HZ steps per second.

module top #(
    parameter int CLK_HZ  = 27_000_000,  // onboard crystal
    parameter int STEP_HZ = 4            // LED steps per second
) (
    input  logic       clk,              // 27 MHz crystal
    output logic [5:0] led               // onboard LEDs, active-low (0 = on)
);

    localparam int DIV = CLK_HZ / STEP_HZ;  // clock cycles per LED step

    // Power-on values: Gowin FPGAs load flip-flop initial values at
    // configuration, so no reset button is needed for this demo.
    logic [$clog2(DIV)-1:0] div_cnt = '0;
    logic [5:0]             pattern = 6'b000001;  // one-hot: which LED is lit

    always_ff @(posedge clk) begin
        if (div_cnt == DIV - 1) begin
            div_cnt <= '0;
            pattern <= {pattern[4:0], pattern[5]};  // rotate left by one
        end else begin
            div_cnt <= div_cnt + 1'b1;
        end
    end

    assign led = ~pattern;  // invert because the LEDs are active-low

endmodule
