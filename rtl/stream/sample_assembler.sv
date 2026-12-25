// Sample assembler: rebuilds 14-bit audio samples from the UART byte stream.
//
// The Mac sends each sample as TWO bytes:
//     first byte:   1 h h h h h h h     (bit 7 = 1, then the top 7 bits of the sample)
//     second byte:  0 l l l l l l l     (bit 7 = 0, then the bottom 7 bits)
// Because bit 7 says which half a byte is, the stream re-synchronizes itself: if
// the FPGA starts listening halfway through a sample, it just waits for the next
// "1" byte. (Interview point: this is called self-synchronizing framing.)
//
// Output: the 14-bit sample, shifted left 2 to make a 16-bit signed sample.

module sample_assembler (
    input  logic               clk,
    input  logic               rst,
    input  logic [7:0]         byte_in,
    input  logic               byte_valid,
    output logic signed [15:0] sample,
    output logic               sample_valid    // 1-clock pulse per complete sample
);

    logic [6:0] hi;        // top 7 bits, saved from the first byte
    logic       have_hi;   // 1 = we've seen a first byte and are waiting for the second

    // TODO: one always_ff block.
    //   - every clock: sample_valid <= 0 (default)
    //   - on rst: have_hi <= 0
    //   - when byte_valid:
    //       if byte_in[7] is 1  -> it's a first byte: save byte_in[6:0] into hi, set have_hi
    //       else if have_hi     -> it's the matching second byte:
    //                                sample <= {hi, byte_in[6:0], 2'b00};
    //                                sample_valid <= 1; have_hi <= 0
    //       (a second byte with no first byte before it is ignored -- that's the resync)
    always_ff @(posedge clk) begin
        sample_valid <= 0; // default
        if (rst) begin
            have_hi <= 0;
        end else if (byte_valid) begin
            if (byte_in[7]) begin // is the top bit of this byte a 1
                hi <= byte_in[6:0];
                have_hi <= 1;
            end else if (have_hi) begin // second byte
                sample <= {hi, byte_in[6:0], 2'b00}; // glues bits together and shifts left 2
                sample_valid <= 1;
                have_hi <= 0;
            end
        end
    end
endmodule
