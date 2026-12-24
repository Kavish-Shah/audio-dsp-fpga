// Ping-pong capture buffer: 1024 x 16-bit, split into two 512-sample halves.
//
// Incoming samples fill one half. When it's full, `frame_ready` pulses with
// `ready_half` naming the full half, and filling continues into the other half.
// So one half can be read (windowed into the FFT) while the next frame arrives.
//
// Read port: rd_half/rd_idx in, rd_data out one clock later.

module capture #(
    parameter int LOG2N = 9
) (
    input  logic               clk,
    input  logic               rst,
    input  logic signed [15:0] sample,
    input  logic               sample_valid,
    output logic               frame_ready,   // 1-clock pulse: a half just filled
    output logic               ready_half,    // which half is full
    input  logic               rd_half,
    input  logic [LOG2N-1:0]   rd_idx,
    output logic signed [15:0] rd_data
);

    logic [15:0]      mem [0:(1 << (LOG2N + 1)) - 1];
    logic             wr_half;
    logic [LOG2N-1:0] wr_idx;

    always_ff @(posedge clk) begin
        if (rst) begin
            wr_half     <= 1'b0;
            wr_idx      <= '0;
            frame_ready <= 1'b0;
            ready_half  <= 1'b0;
        end else begin
            frame_ready <= 1'b0;
            if (sample_valid) begin
                wr_idx <= wr_idx + 1'b1;
                if (wr_idx == '1) begin          // last slot of this half
                    frame_ready <= 1'b1;
                    ready_half  <= wr_half;
                    wr_half     <= ~wr_half;
                end
            end
        end
    end

    // memory kept in its own blocks (no reset) so synthesis maps it to block RAM
    always_ff @(posedge clk) if (sample_valid) mem[{wr_half, wr_idx}] <= sample;
    always_ff @(posedge clk) rd_data <= mem[{rd_half, rd_idx}];

endmodule
