// 640x480 @ 60 Hz video timing generator (pixel clock 25.2 MHz).
//
// Two counters sweep the whole frame, including the invisible blanking areas:
//   hc: 0..799 across a line   (640 visible + 16 front porch + 96 sync + 48 back porch)
//   vc: 0..524 down the frame   (480 visible + 10 front porch +  2 sync + 33 back porch)
// The monitor locks onto the sync pulses; "de" (data enable) marks visible pixels.
//
// All outputs are registered from the same counter values, so they line up
// with each other (1 clock of latency).

module video_timing #(
    parameter int H_ACTIVE = 640,
    parameter int H_FRONT  = 16,
    parameter int H_SYNC   = 96,
    parameter int H_BACK   = 48,
    parameter int V_ACTIVE = 480,
    parameter int V_FRONT  = 10,
    parameter int V_SYNC   = 2,
    parameter int V_BACK   = 33
) (
    input  logic       clk,          // pixel clock
    input  logic       rst,          // synchronous, active-high
    output logic       hsync,        // active-low for 640x480
    output logic       vsync,        // active-low for 640x480
    output logic       de,           // 1 = visible pixel
    output logic [9:0] x,            // pixel column (valid when de = 1)
    output logic [9:0] y,            // pixel row    (valid when de = 1)
    output logic       frame_start   // 1-cycle pulse at the top-left pixel
);

    localparam int H_TOTAL = H_ACTIVE + H_FRONT + H_SYNC + H_BACK;  // 800
    localparam int V_TOTAL = V_ACTIVE + V_FRONT + V_SYNC + V_BACK;  // 525

    logic [9:0] hc, vc;

    // Counters: hc wraps every line, vc steps once per line and wraps every frame.
    always_ff @(posedge clk) begin
        if (rst) begin
            hc <= '0;
            vc <= '0;
        end else if (hc == H_TOTAL - 1) begin
            hc <= '0;
            vc <= (vc == V_TOTAL - 1) ? '0 : vc + 1'b1;
        end else begin
            hc <= hc + 1'b1;
        end
    end

    // Outputs decoded from the counters, all registered together.
    always_ff @(posedge clk) begin
        de          <= (hc < H_ACTIVE) && (vc < V_ACTIVE);
        hsync       <= ~((hc >= H_ACTIVE + H_FRONT) && (hc < H_ACTIVE + H_FRONT + H_SYNC));
        vsync       <= ~((vc >= V_ACTIVE + V_FRONT) && (vc < V_ACTIVE + V_FRONT + V_SYNC));
        x           <= hc;
        y           <= vc;
        frame_start <= (hc == 0) && (vc == 0);
    end

endmodule
