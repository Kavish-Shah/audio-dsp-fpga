// Readout: turns FFT bins 1..64 into 64 bar heights and sends them out, one per clock.
//
// For each bin: read re/im from the FFT core, power = re^2 + im^2, then a cheap
// log2 (position of the leading 1, plus the next 3 bits as a fraction), then scale
// to pixels. A log scale is what makes quiet and loud sounds both visible.
//
// Matches python/spectrum_model.py bar_height(). Pipeline, one bar per clock:
//   clock 0: rd_addr = bin
//   clock 1: re/im arrive from the FFT RAM -> power (registered)
//   clock 2: log2 + scale -> bar_height (registered)
//   clock 3: bar_valid / bar_first / bar_height out; done pulses with the last bar

module readout #(
    parameter int LOG2N     = 9,
    parameter int DATA_W    = 18,
    parameter int NUM_BARS  = 64,
    parameter int FIRST_BIN = 1,
    parameter int LOG_FLOOR = 32
) (
    input  logic                     clk,
    input  logic                     rst,
    input  logic                     start,
    output logic                     busy,
    output logic                     done,        // 1-clock pulse, with the last bar
    // FFT read port
    output logic [LOG2N-1:0]         rd_addr,
    input  logic signed [DATA_W-1:0] rd_re,
    input  logic signed [DATA_W-1:0] rd_im,
    // bar output (to the async FIFO)
    output logic                     bar_valid,
    output logic                     bar_first,   // 1 with the first bar of a frame
    output logic [8:0]               bar_height
);

    localparam int PW = 2 * DATA_W;   // power width: 36 bits

    // log2 with 3 fraction bits: 8 * (position of leading 1) + next 3 bits; 0 for p = 0
    function automatic logic [8:0] log2_q3(input logic [PW-1:0] p);
        int            msb;
        logic [PW+2:0] shifted;
        msb = -1;
        for (int i = 0; i < PW; i++) if (p[i]) msb = i;
        if (msb < 0) return '0;
        shifted = {p, 3'b000} >> msb;           // leading 1 lands at bit 3
        return 9'(8 * msb) + 9'(shifted[2:0]);
    endfunction

    // ---- stage 0: issue bin addresses ----
    logic [6:0] n;
    logic       issuing;
    assign rd_addr = LOG2N'(FIRST_BIN) + LOG2N'(n);

    // ---- pipeline registers ----
    logic          v1, first1, last1;          // stage 1: RAM data arriving
    logic          v2, first2, last2;          // stage 2: power valid
    logic [PW-1:0] power;

    // height from power (combinational), registered in stage 2 -> 3
    logic signed [9:0] v;
    logic        [9:0] h_raw;
    always_comb begin
        v     = $signed({1'b0, log2_q3(power)}) - 10'(LOG_FLOOR);
        h_raw = (v <= 0) ? 10'd0 : 10'((v <<< 1) + (v >>> 1));   // x 2.5
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            issuing   <= 1'b0;
            n         <= '0;
            v1        <= 1'b0;
            v2        <= 1'b0;
            bar_valid <= 1'b0;
            done      <= 1'b0;
        end else begin
            // stage 0
            if (start && !issuing) begin
                issuing <= 1'b1;
                n       <= '0;
            end else if (issuing) begin
                if (n == NUM_BARS - 1) issuing <= 1'b0;
                else                   n <= n + 1'b1;
            end
            // stage 0 -> 1
            v1     <= issuing;
            first1 <= issuing && (n == 0);
            last1  <= issuing && (n == NUM_BARS - 1);
            // stage 1 -> 2: rd_re/rd_im are the data for the address issued last clock
            v2     <= v1;
            first2 <= first1;
            last2  <= last1;
            power  <= PW'(rd_re * rd_re) + PW'(rd_im * rd_im);
            // stage 2 -> 3
            bar_valid  <= v2;
            bar_first  <= first2;
            bar_height <= (h_raw > 10'd479) ? 9'd479 : h_raw[8:0];
            done       <= last2;
        end
    end

    assign busy = issuing || v1 || v2;

endmodule
