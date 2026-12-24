// Spectrum display (pixel clock domain).
//
// Drains the async FIFO whenever it has data. Each word is {first, height}: `first`
// marks bar 0 of a new frame, which keeps the bar index in sync even if a word were
// ever lost. Heights land in a 64-entry register array; the renderer draws 64 bars
// on the same layout as the Phase 1 test pattern (8 px pitch, x = 64..575).

module spectrum_display #(
    parameter int NUM_BARS = 64
) (
    input  logic       clk,         // pixel clock
    input  logic       rst,
    // FIFO read side
    input  logic       fifo_empty,
    input  logic [9:0] fifo_data,   // {first, height[8:0]}
    output logic       fifo_rd,
    // pixel position in, color out
    input  logic [9:0] x,
    input  logic [9:0] y,
    output logic [7:0] r,
    output logic [7:0] g,
    output logic [7:0] b
);

    logic [8:0] heights [0:NUM_BARS-1];
    logic [5:0] wr_idx;

    assign fifo_rd = !fifo_empty;   // always drain

    always_ff @(posedge clk) begin
        if (rst) begin
            wr_idx <= '0;
        end else if (fifo_rd) begin
            if (fifo_data[9]) begin             // first bar of a frame
                heights[0] <= fifo_data[8:0];
                wr_idx     <= 6'd1;
            end else begin
                heights[wr_idx] <= fifo_data[8:0];
                wr_idx          <= wr_idx + 1'b1;
            end
        end
    end

    // ---- renderer ----
    localparam logic [9:0] BARS_X0 = 10'd64;
    localparam logic [9:0] BARS_X1 = 10'd576;
    localparam logic [9:0] BOTTOM  = 10'd479;

    logic [9:0] xo;
    logic [5:0] idx;
    logic [2:0] sub;
    logic [8:0] h;
    logic [9:0] above;   // pixels above the bottom row

    assign xo    = x - BARS_X0;
    assign idx   = xo[8:3];
    assign sub   = xo[2:0];
    assign h     = heights[idx];
    assign above = BOTTOM - y;

    always_comb begin
        {r, g, b} = 24'h000000;
        if (x >= BARS_X0 && x < BARS_X1 && sub < 3'd6 && y <= BOTTOM && above < {1'b0, h}) begin
            if (above > 10'd300)      {r, g, b} = 24'hFF4030;   // loud: red top
            else if (above > 10'd200) {r, g, b} = 24'hFFD020;   // yellow middle
            else                      {r, g, b} = 24'h20E040;   // green base
        end
    end

endmodule
