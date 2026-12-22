// Phase 1 top level: 640x480 @ 60 Hz test pattern over HDMI.
//
// Clocks:
//   clk     27 MHz crystal
//   ser_clk 126 MHz from the rPLL (27 x 14 / 3)   -> serializers
//   pix_clk 25.2 MHz = ser_clk / 5 via CLKDIV     -> timing, pattern, encoders
//
// Gowin_rPLL and Gowin_CLKDIV are generated with Gowin's IP Core Generator
// (see README). If your generated modules use different port names, match them here.
//
// LED0 lights when the PLL is locked.

module top_video #(
    parameter int PATTERN = 1   // 0 = color bars, 1 = 64 test bars
) (
    input  logic       clk,
    output logic       tmds_clk_p,
    output logic       tmds_clk_n,
    output logic [2:0] tmds_d_p,
    output logic [2:0] tmds_d_n,
    output logic [5:0] led
);

    // ---------------- clocks ----------------
    logic ser_clk, pix_clk, pll_lock;

    Gowin_rPLL u_pll (
        .clkin (clk),
        .clkout(ser_clk),
        .lock  (pll_lock)
    );

    Gowin_CLKDIV u_clkdiv (
        .hclkin(ser_clk),
        .resetn(pll_lock),
        .clkout(pix_clk)
    );

    // ---------------- reset ----------------
    // Hold the pixel domain in reset until the PLL locks; release it
    // synchronously to pix_clk so every flip-flop leaves reset on the same edge.
    logic [1:0] rst_sync = 2'b11;
    always_ff @(posedge pix_clk or negedge pll_lock) begin
        if (!pll_lock) rst_sync <= 2'b11;
        else           rst_sync <= {rst_sync[0], 1'b0};
    end
    logic rst;
    assign rst = rst_sync[1];

    // ---------------- video pipeline ----------------
    logic       hsync, vsync, de, frame_start;
    logic [9:0] x, y;
    logic [7:0] r, g, b;

    video_timing u_timing (
        .clk(pix_clk), .rst(rst),
        .hsync(hsync), .vsync(vsync), .de(de),
        .x(x), .y(y), .frame_start(frame_start)
    );

    test_pattern #(.MODE(PATTERN)) u_pattern (
        .x(x), .y(y), .r(r), .g(g), .b(b)
    );

    hdmi_tx u_tx (
        .pix_clk(pix_clk), .ser_clk(ser_clk), .rst(rst),
        .de(de), .hsync(hsync), .vsync(vsync),
        .r(r), .g(g), .b(b),
        .tmds_clk_p(tmds_clk_p), .tmds_clk_n(tmds_clk_n),
        .tmds_d_p(tmds_d_p),     .tmds_d_n(tmds_d_n)
    );

    assign led = {5'b11111, ~pll_lock};  // active-low: LED0 on = PLL locked

endmodule
