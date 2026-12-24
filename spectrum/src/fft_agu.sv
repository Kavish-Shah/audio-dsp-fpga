// FFT address generator ("AGU"): decides WHICH two values the butterfly works on next.
// YOU write the body. The test (sim/test_agu.py) checks every address against
// python/fft_model.py's agu_sequence() -- all 2,304 butterflies for N = 512.
//
// Two counters:
//   stage s : 0 .. LOG2N-1                (9 stages for N = 512)
//   bf      : 0 .. N/2-1, the butterfly number within the stage (256 per stage)
//
// From (s, bf), three outputs (pure combinational logic):
//   addr_a = bf with a 0 bit INSERTED at bit position s
//              e.g. s = 1, bf = 0b0101  ->  addr_a = 0b01001
//              (bits below s stay put, bits at s and above move up by one)
//   addr_b = addr_a with bit s set to 1    (the partner, 2**s further on)
//   tw_k   = (low s bits of bf) shifted left by (LOG2N-1-s)
//
// Control:
//   start   : 1-cycle pulse. Reset both counters to 0 and set busy.
//   advance : while busy, move to the next butterfly (bf + 1). When bf reaches
//             its last value, wrap bf to 0 and go to the next stage. After the
//             last butterfly of the last stage, clear busy.
//   last    : 1 while pointing at the very last butterfly (last stage, last bf).

module fft_agu #(
    parameter int LOG2N = 9
) (
    input  logic             clk,
    input  logic             rst,       // synchronous, active-high
    input  logic             start,
    input  logic             advance,
    output logic [LOG2N-1:0] addr_a,
    output logic [LOG2N-1:0] addr_b,
    output logic [LOG2N-2:0] tw_k,
    output logic             busy,
    output logic             last
);

    // Counters (already declared for you)
    logic [$clog2(LOG2N)-1:0] s;    // stage: needs enough bits to count to LOG2N-1
    logic [LOG2N-2:0]         bf;   // butterfly within the stage: 0 .. N/2-1

    // TODO 1: always_ff block for s, bf and busy.
    //   rst            -> s = 0, bf = 0, busy = 0
    //   start          -> s = 0, bf = 0, busy = 1
    //   busy & advance -> bf + 1; or, if bf is at its max, bf = 0 and s + 1;
    //                     or, if that was also the last stage, busy = 0.
    //   Hint: bf's max value is '1 (all ones). The last stage is LOG2N-1.
    always_ff @(posedge clk) begin
        if (rst) begin
            s <= 0;
            bf <= 0;
            busy <=0;
        end else if (start) begin
            s <= 0;
            bf <= 0;
            busy <= 1;
        end else if (busy & advance) begin
            if (bf == '1) begin  // last butterfly of this stage
                bf <= 0;
                if (s == LOG2N - 1) // last stage
                    busy <= 0; // FFT finished
                else 
                    s <= s + 1; // next stage
            end else begin
                bf <= bf + 1; // next butterfly, same stage
            end
        end
    end

        



    // TODO 2: last = 1 when s is the last stage AND bf is at its max.
    assign last = (s == LOG2N - 1) && (bf == '1);

    // TODO 3: addr_a, addr_b, tw_k from s and bf (see the formulas above).
    //   Hint: "low s bits of bf" = bf & ((1 << s) - 1).
    //   Hint: shifting by a signal amount is fine:  x << s,  x >> s.
    //   Hint: widen bf to LOG2N bits before shifting
    //   addr_a = bf with a 0 bit INSERTED at bit position s
//              e.g. s = 1, bf = 0b0101  ->  addr_a = 0b01001
//              (bits below s stay put, bits at s and above move up by one)
//   addr_b = addr_a with bit s set to 1    (the partner, 2**s further on)
//   tw_k   = (low s bits of bf) shifted left by (LOG2N-1-s) left, or the top bit falls off.
    logic [LOG2N-1:0] bfw, mask, low, high;
    assign bfw    = {1'b0, bf}; // widen bf to LOG2N bits so we can shift it
    assign mask   = (1 << s) - 1; // low s bits are 1, high bits are 0
    assign low    = bfw & mask; // extract low s bits
    assign high   = (bfw >> s) << (s + 1); // extract high bits and shift them up by 1 to make room for the inserted 0
    assign addr_a = high | low; // glues pieces together with a 0 in the gap

    assign addr_b = addr_a | (1 << s); // set bit s to 1

    assign tw_k   = low << (LOG2N - 1 - s); // shift low s bits left by (LOG2N-1-s)
endmodule
