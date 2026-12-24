// Window loader: copies one 512-sample half from the capture buffer into the FFT,
// multiplying each sample by the Hann window on the way.
//
// Pipeline (one sample per clock):
//   clock 0: address capture[half][i] and hann[i]
//   clock 1: both arrive; multiply and register
//   clock 2: write the product into the FFT core (load_en, load_addr = i)
// start -> 514 clocks later done pulses.
//
// Math matches python/spectrum_model.py apply_window(): (sample * hann) >>> 16.

module window_loader #(
    parameter int LOG2N = 9
) (
    input  logic               clk,
    input  logic               rst,
    input  logic               start,
    input  logic               half,          // which capture half to load
    output logic               busy,
    output logic               done,          // 1-clock pulse
    // capture read port
    output logic               cap_half,
    output logic [LOG2N-1:0]   cap_idx,
    input  logic signed [15:0] cap_data,
    // FFT load port
    output logic               load_en,
    output logic [LOG2N-1:0]   load_addr,
    output logic signed [15:0] load_data
);

    logic [LOG2N-1:0] idx;          // address being issued
    logic             issuing;      // issuing addresses this clock
    logic             v1;           // stage-1 valid (data arriving from RAM/ROM)
    logic [LOG2N-1:0] idx1;
    logic [15:0]      hann;

    hann_rom u_hann (.clk(clk), .addr(idx), .q(hann));

    assign cap_half = half;
    assign cap_idx  = idx;

    // signed 16 x unsigned 16 (as signed 17) -> 33 bits; >>> 16 fits back in 16
    logic signed [32:0] prod;
    assign prod = cap_data * $signed({1'b0, hann});

    always_ff @(posedge clk) begin
        if (rst) begin
            issuing <= 1'b0;
            idx     <= '0;
            v1      <= 1'b0;
            load_en <= 1'b0;
            done    <= 1'b0;
        end else begin
            done <= 1'b0;
            // stage 0: issue addresses
            if (start && !issuing) begin
                issuing <= 1'b1;
                idx     <= '0;
            end else if (issuing) begin
                if (idx == '1) issuing <= 1'b0;
                else           idx <= idx + 1'b1;
            end
            // stage 1: data for the address issued last clock
            v1   <= issuing;
            idx1 <= idx;
            // stage 2: write into the FFT
            load_en   <= v1;
            load_addr <= idx1;
            load_data <= prod[31:16];
            if (v1 && idx1 == '1) done <= 1'b1;
        end
    end

    assign busy = issuing || v1 || load_en;

endmodule
