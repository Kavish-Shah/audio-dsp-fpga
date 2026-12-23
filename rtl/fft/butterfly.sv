// Radix-2 butterfly: the one math block the whole FFT is built from.
// YOU write the body. The test (sim/test_butterfly.py) grades it against
// python/fft_model.py's butterfly() -- it must match bit for bit.
//
// Math (from fft_model.py):
//     t  = B * W                 complex multiply; each product >>> 15
//     A' = (A + t) >>> 1
//     B' = (A - t) >>> 1
// where, written out in real/imag parts:
//     tr = (br*wr - bi*wi) >>> 15
//     ti = (br*wi + bi*wr) >>> 15
//
// Timing: outputs are REGISTERED -- inputs present before a rising edge show up
// on the outputs right after that edge (latency = 1 clock).

module butterfly #(
    parameter int DATA_W = 18,   // sample width (signed)
    parameter int TW_W   = 16    // twiddle width (signed, Q1.15)
) (
    input  logic                     clk,
    input  logic signed [DATA_W-1:0] ar, ai,   // A (real, imag)
    input  logic signed [DATA_W-1:0] br, bi,   // B
    input  logic signed [TW_W-1:0]   wr, wi,   // twiddle W
    output logic signed [DATA_W-1:0] xr, xi,   // A' = (A + t) / 2
    output logic signed [DATA_W-1:0] yr, yi    // B' = (A - t) / 2
);

    // TODO 1: the four products. How wide must each one be so nothing is lost?
    //         (DATA_W-bit signed times TW_W-bit signed = ? bits)
    logic signed [DATA_W+TW_W-1:0] br_wr, bi_wi, br_wi, bi_wr;

    assign br_wr = br * wr;
    assign bi_wi = bi * wi;
    assign br_wi = br * wi;
    assign bi_wr = bi * wr;

    // TODO 2: tr and ti -- combine the products, then arithmetic-shift right by TW_W-1.
    //         Watch the width of the sum/difference (one bit wider than a product).
    logic signed [DATA_W+TW_W:0] tr, ti;

    assign tr = (br_wr - bi_wi) >>> (TW_W-1); // must be 15 bits wide
    assign ti = (br_wi + bi_wr) >>> (TW_W-1); // must be 15 bits wide

    // TODO 3: A + t and A - t. Width?
    logic signed [DATA_W+1:0] sum_r, sum_i, diff_r, diff_i;

    assign sum_r = ar + tr;
    assign sum_i = ai + ti;
    assign diff_r = ar - tr;
    assign diff_i = ai - ti;

    // TODO 4: register the outputs on posedge clk, each shifted right by 1 (>>>, not >>),
    //         keeping the low DATA_W bits.
    always_ff @(posedge clk) begin
        xr <= sum_r  >>> 1;    // A' real
        xi <= sum_i  >>> 1;    // A' imag
        yr <= diff_r >>> 1;    // B' real
        yi <= diff_i >>> 1;    // B' imag
end
endmodule
