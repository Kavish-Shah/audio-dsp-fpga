// Asynchronous FIFO: passes data safely between two unrelated clocks.
// (Cummings, "Simulation and Synthesis Techniques for Asynchronous FIFO Design", SNUG 2002.)
//
// The problem: a signal from another clock domain can change right as you sample
// it, leaving a flip-flop briefly undecided (metastable). And a multi-bit counter
// sampled mid-change can read as garbage (e.g. 0111 -> 1000 caught half-way).
//
// The fix used here:
//   1. Each side keeps its own pointer in its own clock domain.
//   2. Pointers cross to the other side in Gray code, where only ONE bit changes
//      per step, so a pointer caught mid-change is off by at most one: never garbage.
//   3. Each crossing goes through two flip-flops in a row (a 2-FF synchronizer),
//      giving any metastable value a full clock to settle.
//   4. Pointers have one extra wrap bit, so full and empty can be told apart:
//        empty: read pointer == synchronized write pointer
//        full:  top two bits differ, the rest match (in Gray code)
// A synchronized pointer is a little stale, which only ever makes the FIFO look
// fuller (writer) or emptier (reader) than it really is: safe, never wrong.
//
// Read data is first-word fall-through: rdata shows the oldest word whenever !rempty.

module async_fifo #(
    parameter int WIDTH  = 10,
    parameter int ADDR_W = 7          // 2**7 = 128 words deep
) (
    // write side
    input  logic             wclk,
    input  logic             wrst,
    input  logic             winc,
    input  logic [WIDTH-1:0] wdata,
    output logic             wfull,
    // read side
    input  logic             rclk,
    input  logic             rrst,
    input  logic             rinc,
    output logic [WIDTH-1:0] rdata,
    output logic             rempty
);

    logic [WIDTH-1:0] mem [0:(1 << ADDR_W) - 1];

    // binary and Gray pointers, one extra bit for wrap
    logic [ADDR_W:0] wbin, wgray, rbin, rgray;
    logic [ADDR_W:0] wq1_rgray, wq2_rgray;    // read pointer, synced into wclk
    logic [ADDR_W:0] rq1_wgray, rq2_wgray;    // write pointer, synced into rclk

    function automatic logic [ADDR_W:0] bin2gray(input logic [ADDR_W:0] b);
        return b ^ (b >> 1);
    endfunction

    // ---------------- write domain ----------------
    logic [ADDR_W:0] wbin_next, wgray_next;
    assign wbin_next  = wbin + (winc && !wfull);
    assign wgray_next = bin2gray(wbin_next);

    always_ff @(posedge wclk) begin
        if (wrst) begin
            wbin  <= '0;
            wgray <= '0;
            wfull <= 1'b0;
        end else begin
            wbin  <= wbin_next;
            wgray <= wgray_next;
            wfull <= (wgray_next == {~wq2_rgray[ADDR_W:ADDR_W-1], wq2_rgray[ADDR_W-2:0]});
        end
    end

    always_ff @(posedge wclk) if (winc && !wfull) mem[wbin[ADDR_W-1:0]] <= wdata;

    // read pointer -> write domain (2-FF synchronizer)
    always_ff @(posedge wclk) begin
        if (wrst) {wq2_rgray, wq1_rgray} <= '0;
        else      {wq2_rgray, wq1_rgray} <= {wq1_rgray, rgray};
    end

    // ---------------- read domain ----------------
    logic [ADDR_W:0] rbin_next, rgray_next;
    assign rbin_next  = rbin + (rinc && !rempty);
    assign rgray_next = bin2gray(rbin_next);

    always_ff @(posedge rclk) begin
        if (rrst) begin
            rbin   <= '0;
            rgray  <= '0;
            rempty <= 1'b1;
        end else begin
            rbin   <= rbin_next;
            rgray  <= rgray_next;
            rempty <= (rgray_next == rq2_wgray);
        end
    end

    assign rdata = mem[rbin[ADDR_W-1:0]];

    // write pointer -> read domain (2-FF synchronizer)
    always_ff @(posedge rclk) begin
        if (rrst) {rq2_wgray, rq1_wgray} <= '0;
        else      {rq2_wgray, rq1_wgray} <= {rq1_wgray, wgray};
    end

endmodule
