// TMDS encoder (DVI 1.0 spec), one per color channel.
//
// Turns each 8-bit color value into a 10-bit symbol that:
//   1. has few bit transitions (step 1: XOR or XNOR chain), which makes it easy
//      to send at 252 Mbit/s, and
//   2. stays DC-balanced over time (step 2: optionally invert the symbol so the
//      running count of 1s vs 0s stays near zero).
// During blanking (de = 0) it sends one of four fixed control symbols instead;
// the blue channel uses these to carry hsync/vsync.
//
// Latency: 1 clock.

module tmds_encoder (
    input  logic       clk,
    input  logic       rst,
    input  logic       de,     // 1 = send pixel data, 0 = send control symbol
    input  logic [7:0] d,      // pixel data
    input  logic [1:0] c,      // control bits {c1, c0}, used when de = 0
    output logic [9:0] q       // 10-bit symbol, bit 0 is sent first
);

    // Number of 1s in a byte.
    function automatic logic [3:0] ones8(input logic [7:0] v);
        logic [3:0] n;
        n = '0;
        for (int i = 0; i < 8; i++) n = n + v[i];
        return n;
    endfunction

    // Step 1: transition-minimizing XOR/XNOR chain. Bit 8 records which was used.
    function automatic logic [8:0] minimize(input logic [7:0] v);
        logic [8:0] m;
        logic       use_xnor;
        logic [3:0] n1;
        n1       = ones8(v);
        use_xnor = (n1 > 4'd4) || (n1 == 4'd4 && v[0] == 1'b0);
        m[0]     = v[0];
        for (int i = 1; i < 8; i++) m[i] = use_xnor ? ~(m[i-1] ^ v[i]) : (m[i-1] ^ v[i]);
        m[8]     = ~use_xnor;
        return m;
    endfunction

    logic        [8:0] qm;
    logic signed [5:0] diff;   // (#1s - #0s) in qm[7:0], range -8..+8
    logic signed [5:0] cnt;    // running disparity of everything sent so far

    assign qm   = minimize(d);
    assign diff = $signed({1'b0, ones8(qm[7:0]), 1'b0}) - 6'sd8;  // 2*ones - 8

    // Step 2: DC balance. Invert the data bits when that pulls cnt back toward 0;
    // bit 9 tells the receiver whether we inverted.
    always_ff @(posedge clk) begin
        if (rst) begin
            q   <= '0;
            cnt <= '0;
        end else if (!de) begin
            cnt <= '0;
            case (c)
                2'b00:   q <= 10'b1101010100;
                2'b01:   q <= 10'b0010101011;
                2'b10:   q <= 10'b0101010100;
                default: q <= 10'b1010101011;
            endcase
        end else if (cnt == 0 || diff == 0) begin
            q   <= {~qm[8], qm[8], qm[8] ? qm[7:0] : ~qm[7:0]};
            cnt <= qm[8] ? cnt + diff : cnt - diff;
        end else if ((cnt > 0 && diff > 0) || (cnt < 0 && diff < 0)) begin
            q   <= {1'b1, qm[8], ~qm[7:0]};
            cnt <= cnt + (qm[8] ? 6'sd2 : 6'sd0) - diff;
        end else begin
            q   <= {1'b0, qm[8], qm[7:0]};
            cnt <= cnt - (qm[8] ? 6'sd0 : 6'sd2) + diff;
        end
    end

endmodule
