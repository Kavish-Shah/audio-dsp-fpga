// Top level: audio (streamed from the Mac over USB, or the on-chip test tone)
// -> FFT -> live spectrum on HDMI.
//
// Two clock domains, one crossing:
//   clk (27 MHz crystal)      : DSP core (tone, capture, window, FFT, bar heights)
//   pix_clk (25.2 MHz, PLL)   : video timing, display, HDMI encoders
//   async_fifo                : the only path between them
//
// Audio source: samples streamed over the USB serial link (python/stream_audio.py)
// are used whenever they're arriving; otherwise the test tone plays.
// Buttons: S2 raises the test tone by one bin (82.4 Hz), S1 lowers it. Starts at bin 12 (~1 kHz).
// LEDs (on = lit): LED0 PLL locked, LED1 frame heartbeat (toggles each frame),
//                  LED2 DSP overrun (should stay off), LED3 FIFO overflow (should stay off),
//                  LED4 streamed audio active.

module top_spectrum (
    input  logic       clk,
    input  logic       btn_s1,
    input  logic       btn_s2,
    input  logic       uart_rx,     // serial data from the USB chip (pin 70)
    output logic       tmds_clk_p,
    output logic       tmds_clk_n,
    output logic [2:0] tmds_d_p,
    output logic [2:0] tmds_d_n,
    output logic [5:0] led
);

    // ================= 27 MHz domain =================
    // Power-on reset: hold for 16 clocks after configuration.
    logic [3:0] por = '0;
    logic       rst_sys;
    always_ff @(posedge clk) if (por != '1) por <= por + 1'b1;
    assign rst_sys = (por != '1);

    // ---- buttons: synchronize, debounce (~10 ms), detect presses ----
    // The level a button reads right after reset is taken as "released", so this
    // works whether the board's buttons read 1 or 0 when pressed.
    logic [1:0] s1_sync, s2_sync;
    always_ff @(posedge clk) begin
        s1_sync <= {s1_sync[0], btn_s1};
        s2_sync <= {s2_sync[0], btn_s2};
    end

    logic [17:0] deb_cnt;
    logic        deb_tick, idle_known;
    logic        s1_idle, s2_idle, s1_prev, s2_prev;
    logic [6:0]  bin_no;

    always_ff @(posedge clk) begin
        if (rst_sys) begin
            deb_cnt    <= '0;
            idle_known <= 1'b0;
            bin_no     <= 7'd12;
        end else begin
            deb_cnt <= deb_cnt + 1'b1;
            if (deb_cnt == '0) begin                    // every 2^18 clocks ~ 9.7 ms
                if (!idle_known) begin
                    s1_idle    <= s1_sync[1];
                    s2_idle    <= s2_sync[1];
                    s1_prev    <= s1_sync[1];
                    s2_prev    <= s2_sync[1];
                    idle_known <= 1'b1;
                end else begin
                    s1_prev <= s1_sync[1];
                    s2_prev <= s2_sync[1];
                    // new press = was idle last sample, not idle now
                    if (s2_prev == s2_idle && s2_sync[1] != s2_idle && bin_no < 7'd64) bin_no <= bin_no + 1'b1;
                    if (s1_prev == s1_idle && s1_sync[1] != s1_idle && bin_no > 7'd1)  bin_no <= bin_no - 1'b1;
                end
            end
        end
    end

    // ---- streamed audio in (USB serial, 1 Mbaud) ----
    logic signed [15:0] ext_sample;
    logic               ext_valid, using_ext;
    uart_audio #(.CLKS_PER_BIT(27)) u_uart_audio (
        .clk(clk), .rst(rst_sys), .rx(uart_rx), .sample(ext_sample), .sample_valid(ext_valid)
    );

    // ---- DSP core ----
    logic       bar_valid, bar_first, frame_done, overrun;
    logic [8:0] bar_height;
    dsp_core u_dsp (
        .clk(clk), .rst(rst_sys), .bin_no(bin_no),
        .ext_sample(ext_sample), .ext_valid(ext_valid), .using_ext(using_ext),
        .bar_valid(bar_valid), .bar_first(bar_first), .bar_height(bar_height),
        .frame_done(frame_done), .overrun(overrun)
    );

    logic heartbeat, fifo_overflow;
    logic fifo_full;
    always_ff @(posedge clk) begin
        if (rst_sys) begin
            heartbeat     <= 1'b0;
            fifo_overflow <= 1'b0;
        end else begin
            if (frame_done) heartbeat <= ~heartbeat;
            if (bar_valid && fifo_full) fifo_overflow <= 1'b1;
        end
    end

    // ================= clocks for video =================
    logic ser_clk, pix_clk, pll_lock;
    Gowin_rPLL   u_pll    (.clkin(clk), .clkout(ser_clk), .lock(pll_lock));
    Gowin_CLKDIV u_clkdiv (.hclkin(ser_clk), .resetn(pll_lock), .clkout(pix_clk));

    // ================= 25.2 MHz domain =================
    logic [1:0] rst_pix_sync = 2'b11;
    always_ff @(posedge pix_clk or negedge pll_lock) begin
        if (!pll_lock) rst_pix_sync <= 2'b11;
        else           rst_pix_sync <= {rst_pix_sync[0], 1'b0};
    end
    logic rst_pix;
    assign rst_pix = rst_pix_sync[1];

    // ---- the clock-domain crossing ----
    logic       fifo_empty, fifo_rd;
    logic [9:0] fifo_data;
    async_fifo #(.WIDTH(10), .ADDR_W(7)) u_fifo (
        .wclk(clk),     .wrst(rst_sys), .winc(bar_valid), .wdata({bar_first, bar_height}), .wfull(fifo_full),
        .rclk(pix_clk), .rrst(rst_pix), .rinc(fifo_rd),   .rdata(fifo_data),               .rempty(fifo_empty)
    );

    // ---- video ----
    logic       hsync, vsync, de, frame_start;
    logic [9:0] x, y;
    logic [7:0] r, g, b;

    video_timing u_timing (
        .clk(pix_clk), .rst(rst_pix),
        .hsync(hsync), .vsync(vsync), .de(de), .x(x), .y(y), .frame_start(frame_start)
    );

    spectrum_display u_display (
        .clk(pix_clk), .rst(rst_pix),
        .fifo_empty(fifo_empty), .fifo_data(fifo_data), .fifo_rd(fifo_rd),
        .x(x), .y(y), .r(r), .g(g), .b(b)
    );

    hdmi_tx u_tx (
        .pix_clk(pix_clk), .ser_clk(ser_clk), .rst(rst_pix),
        .de(de), .hsync(hsync), .vsync(vsync), .r(r), .g(g), .b(b),
        .tmds_clk_p(tmds_clk_p), .tmds_clk_n(tmds_clk_n),
        .tmds_d_p(tmds_d_p), .tmds_d_n(tmds_d_n)
    );

    // ================= LEDs (active-low) =================
    assign led = ~{1'b0, using_ext, fifo_overflow, overrun, heartbeat, pll_lock};

endmodule
