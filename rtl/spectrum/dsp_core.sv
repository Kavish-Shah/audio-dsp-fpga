// DSP core (27 MHz domain): test tone -> capture -> window -> FFT -> bar heights.
//
//   dds ──samples──▶ capture (ping-pong) ──frame_ready──▶ frame controller (YOU)
//                         │                                   │ starts, in order:
//                         ▼                                   ▼
//                   window_loader ──load──▶ fft_core ──read──▶ readout ──▶ bar_* out
//
// Every 512 samples (12.1 ms at 42.2 kHz) the capture buffer pulses frame_ready.
// The frame controller then runs three jobs back to back, each with start/done:
//   LOAD    window_loader copies + windows the full half into the FFT   (~514 clocks)
//   RUN     fft_core transforms it                                      (6,912 clocks)
//   READOUT readout turns bins 1..64 into bar heights                  (~67 clocks)
// ~7,500 clocks total, against 327,680 clocks per frame: lots of slack.
//
// overrun goes high (and stays high) if a new frame arrives before the last one
// finished. It should never happen; it's an LED on the board to prove that.
//
// Input source: external samples (audio streamed from the Mac over USB) are used
// whenever they're arriving; if none arrive for EXT_TIMEOUT clocks (~78 ms), the
// on-chip test tone takes over again. using_ext shows which one is live.

module dsp_core #(
    parameter int SAMPLE_DIV  = 640,
    parameter int LOG2N       = 9,
    parameter int EXT_TIMEOUT = 1 << 21
) (
    input  logic       clk,
    input  logic       rst,
    input  logic [6:0] bin_no,       // test-tone frequency in FFT bins
    input  logic signed [15:0] ext_sample,   // streamed audio sample
    input  logic               ext_valid,    // 1-clock pulse per streamed sample
    output logic               using_ext,    // 1 while streamed audio is the source
    output logic       bar_valid,
    output logic       bar_first,
    output logic [8:0] bar_height,
    output logic       frame_done,   // 1-clock pulse after each frame's bars
    output logic       overrun       // sticky: a frame arrived while still busy
);

    // ---------------- test tone ----------------
    logic signed [15:0] tone_sample;
    logic               tone_valid;
    dds #(.SAMPLE_DIV(SAMPLE_DIV), .LOG2N(LOG2N)) u_dds (
        .clk(clk), .rst(rst), .bin_no(bin_no), .sample(tone_sample), .sample_valid(tone_valid)
    );

    // ---------------- source select: streamed audio if it's arriving ----------------
    logic [$clog2(EXT_TIMEOUT+1)-1:0] ext_timer;
    always_ff @(posedge clk) begin
        if (rst)            ext_timer <= '0;
        else if (ext_valid) ext_timer <= EXT_TIMEOUT;
        else if (ext_timer != 0) ext_timer <= ext_timer - 1'b1;
    end
    assign using_ext = ext_valid || (ext_timer != 0);

    logic signed [15:0] sample;
    logic               sample_valid;
    assign sample       = using_ext ? ext_sample : tone_sample;
    assign sample_valid = using_ext ? ext_valid  : tone_valid;

    // ---------------- capture (ping-pong) ----------------
    logic               frame_ready, ready_half, cap_half;
    logic [LOG2N-1:0]   cap_idx;
    logic signed [15:0] cap_data;
    capture #(.LOG2N(LOG2N)) u_cap (
        .clk(clk), .rst(rst), .sample(sample), .sample_valid(sample_valid),
        .frame_ready(frame_ready), .ready_half(ready_half),
        .rd_half(cap_half), .rd_idx(cap_idx), .rd_data(cap_data)
    );

    // ---------------- window loader ----------------
    logic               loader_start, loader_busy, loader_done;
    logic               load_en;
    logic [LOG2N-1:0]   load_addr;
    logic signed [15:0] load_data;
    logic               half_to_load;
    window_loader #(.LOG2N(LOG2N)) u_loader (
        .clk(clk), .rst(rst), .start(loader_start), .half(half_to_load),
        .busy(loader_busy), .done(loader_done),
        .cap_half(cap_half), .cap_idx(cap_idx), .cap_data(cap_data),
        .load_en(load_en), .load_addr(load_addr), .load_data(load_data)
    );

    // ---------------- FFT core (yours, from Phase 2) ----------------
    logic                    fft_start, fft_busy, fft_done;
    logic [LOG2N-1:0]        rd_addr;
    logic signed [17:0]      rd_re, rd_im;
    fft_core #(.LOG2N(LOG2N)) u_fft (
        .clk(clk), .rst(rst),
        .load_en(load_en), .load_addr(load_addr), .load_data(load_data),
        .start(fft_start), .busy(fft_busy), .done(fft_done),
        .rd_addr(rd_addr), .rd_re(rd_re), .rd_im(rd_im)
    );

    // ---------------- readout ----------------
    logic readout_start, readout_busy, readout_done;
    readout #(.LOG2N(LOG2N)) u_readout (
        .clk(clk), .rst(rst), .start(readout_start),
        .busy(readout_busy), .done(readout_done),
        .rd_addr(rd_addr), .rd_re(rd_re), .rd_im(rd_im),
        .bar_valid(bar_valid), .bar_first(bar_first), .bar_height(bar_height)
    );

    assign frame_done = readout_done;

    // The capture buffer holds ready_half steady until the next frame, so the
    // loader can read it the whole time it's copying.
    assign half_to_load = ready_half;

    // ---------------- frame controller ----------------
    typedef enum logic [1:0] {WAIT, LOAD, RUN, READOUT} fstate_t;
    fstate_t fstate;

    // The frame controller: same idea as your FFT state machine, one level up.
    //
    //   state   | waiting for     | when it arrives (same clock)    | next state
    //   --------+-----------------+---------------------------------+-----------
    //   WAIT    | frame_ready     | start the loader                | LOAD
    //   LOAD    | loader_done     | start the FFT                   | RUN
    //   RUN     | fft_done        | start the readout               | READOUT
    //   READOUT | readout_done    | (nothing)                       | WAIT
    //
    // overrun: set to 1 (and keep it 1 until reset) if frame_ready arrives
    //          while fstate is NOT WAIT.

    // TODO 1: three assign lines for the start pulses, e.g.
    //   assign loader_start = (fstate == WAIT) && frame_ready;
    //   ...and the same pattern for fft_start and readout_start.
    assign loader_start = (fstate == WAIT) && frame_ready;
    assign fft_start = (fstate == LOAD) && loader_done;
    assign readout_start = (fstate == RUN) && fft_done;

    // TODO 2: one always_ff for fstate and overrun.
    //   - on rst: fstate <= WAIT; overrun <= 0;
    //   - otherwise: a case (fstate) following the table, plus
    //     "if (frame_ready && fstate != WAIT) overrun <= 1;"
    always_ff @(posedge clk) begin
         if (rst) begin
            fstate <= WAIT;
            overrun <= 0;
         end else begin
            if (frame_ready && fstate != WAIT) overrun <= 1;
            case (fstate)
                WAIT: if (frame_ready) fstate <= LOAD;
                LOAD: if (loader_done) fstate <= RUN;
                RUN: if (fft_done) fstate <= READOUT;
                READOUT: if (readout_done) fstate <= WAIT;
            endcase
         end
    end
endmodule
