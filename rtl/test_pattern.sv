// Test patterns for Phase 1 (pure combinational: pixel position in, color out).
//
//   MODE = 0: eight vertical color bars (proves the HDMI link and color channels)
//   MODE = 1: 64 spectrum-style bars with fixed heights (previews the final display;
//             in Phase 3 the heights come from the FFT instead of test_height()).

module test_pattern #(
    parameter int MODE = 0
) (
    input  logic [9:0] x,
    input  logic [9:0] y,
    output logic [7:0] r,
    output logic [7:0] g,
    output logic [7:0] b
);

    // Bar layout for MODE 1: 64 bars on an 8-pixel pitch (6 px bar + 2 px gap),
    // starting at x = 64, so the bars span x = 64..575 and stay centered.
    localparam logic [9:0] BARS_X0 = 10'd64;
    localparam logic [9:0] BARS_X1 = 10'd576;  // exclusive
    localparam logic [9:0] BOTTOM  = 10'd479;

    // Fixed test heights: a triangle that rises then falls across the 64 bars.
    function automatic logic [9:0] test_height(input logic [5:0] idx);
        logic [4:0] k;
        k = idx[5] ? ~idx[4:0] : idx[4:0];   // 0..31..0
        return 10'(k) * 10'd14 + 10'd20;     // 20..454 pixels
    endfunction

    logic [9:0] xo;   // x relative to the first bar
    logic [5:0] idx;  // which bar
    logic [2:0] sub;  // pixel within the bar's 8-pixel slot

    assign xo  = x - BARS_X0;
    assign idx = xo[8:3];
    assign sub = xo[2:0];

    always_comb begin
        {r, g, b} = 24'h000000;
        if (MODE == 0) begin
            if      (x < 10'd80)  {r, g, b} = 24'hFFFFFF;  // white
            else if (x < 10'd160) {r, g, b} = 24'hFFFF00;  // yellow
            else if (x < 10'd240) {r, g, b} = 24'h00FFFF;  // cyan
            else if (x < 10'd320) {r, g, b} = 24'h00FF00;  // green
            else if (x < 10'd400) {r, g, b} = 24'hFF00FF;  // magenta
            else if (x < 10'd480) {r, g, b} = 24'hFF0000;  // red
            else if (x < 10'd560) {r, g, b} = 24'h0000FF;  // blue
            else                  {r, g, b} = 24'h000000;  // black
        end else begin
            if (x >= BARS_X0 && x < BARS_X1 && sub < 3'd6 && y <= BOTTOM &&
                (BOTTOM - y) < test_height(idx)) begin
                {r, g, b} = 24'h20E040;  // green bar
            end
        end
    end

endmodule
