// DDS (direct digital synthesis) test tone: a sine wave at exactly FFT bin `bin_no`.
//
// Every SAMPLE_DIV clocks (640 -> 27 MHz / 640 = 42,187.5 samples/s) it outputs one
// 16-bit sample. A 32-bit phase accumulator steps by bin_no * 2^32 / 512 per sample;
// its top 10 bits index a 1024-entry sine ROM. Bigger step = faster wrap = higher pitch.
//
// Matches python/spectrum_model.py dds_samples() sample for sample.

module dds #(
    parameter int SAMPLE_DIV = 640,
    parameter int LOG2N      = 9
) (
    input  logic               clk,
    input  logic               rst,
    input  logic [6:0]         bin_no,        // tone frequency, in FFT bins (1..64 used)
    output logic signed [15:0] sample,
    output logic               sample_valid   // 1-clock pulse when `sample` is new
);

    logic [$clog2(SAMPLE_DIV)-1:0] cnt;
    logic                          tick;
    logic [31:0]                   phase;

    always_ff @(posedge clk) begin
        if (rst) begin
            cnt          <= '0;
            tick         <= 1'b0;
            phase        <= '0;
            sample_valid <= 1'b0;
        end else begin
            tick         <= (cnt == SAMPLE_DIV - 1);
            cnt          <= (cnt == SAMPLE_DIV - 1) ? '0 : cnt + 1'b1;
            if (tick) phase <= phase + (32'(bin_no) << (32 - LOG2N));
            sample_valid <= tick;   // ROM output for this phase is ready one clock after tick
        end
    end

    sine_rom u_sine (.clk(clk), .addr(phase[31:22]), .q(sample));

endmodule
