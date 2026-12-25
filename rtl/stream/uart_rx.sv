// UART receiver, 8 data bits, no parity, 1 stop bit ("8N1").
//
// The line idles high. A byte is: start bit (low), 8 data bits LSB first, stop bit (high).
// There is no clock wire, so both ends agree on the bit time in advance:
// CLKS_PER_BIT = clock / baud (27 MHz / 1 Mbaud = 27).
//
// After the falling edge of the start bit we wait half a bit (to land in the
// middle of it), then sample every full bit time -- the middle of each bit is the
// safest place to read it.

module uart_rx #(
    parameter int CLKS_PER_BIT = 27
) (
    input  logic       clk,
    input  logic       rst,
    input  logic       rx,        // serial line from the USB chip (asynchronous!)
    output logic [7:0] data,
    output logic       valid      // 1-clock pulse when `data` is a new byte
);

    // rx comes from outside the chip with no relation to clk: synchronize it.
    logic [1:0] sync;
    logic       rx_s;
    always_ff @(posedge clk) sync <= {sync[0], rx};
    assign rx_s = sync[1];

    typedef enum logic [1:0] {IDLE, START, DATA, STOP} state_t;
    state_t state;

    logic [$clog2(CLKS_PER_BIT)-1:0] cnt;
    logic [2:0]                      bit_i;
    logic [7:0]                      shift;

    always_ff @(posedge clk) begin
        if (rst) begin
            state <= IDLE;
            valid <= 1'b0;
            cnt   <= '0;
        end else begin
            valid <= 1'b0;
            case (state)
                IDLE: if (!rx_s) begin               // start bit begins
                    state <= START;
                    cnt   <= '0;
                end
                START: begin                        // wait to the middle of the start bit
                    if (cnt == CLKS_PER_BIT / 2 - 1) begin
                        cnt   <= '0;
                        bit_i <= '0;
                        if (rx_s) state <= IDLE;    // went high again: just a glitch
                        else      state <= DATA;    // still low: real start bit
                    end else cnt <= cnt + 1'b1;
                end
                DATA: begin                         // sample each bit in its middle
                    if (cnt == CLKS_PER_BIT - 1) begin
                        cnt   <= '0;
                        shift <= {rx_s, shift[7:1]}; // LSB arrives first
                        if (bit_i == 3'd7) state <= STOP;
                        else               bit_i <= bit_i + 1'b1;
                    end else cnt <= cnt + 1'b1;
                end
                STOP: begin
                    if (cnt == CLKS_PER_BIT - 1) begin
                        cnt   <= '0;
                        state <= IDLE;
                        if (rx_s) begin              // good stop bit: accept the byte
                            data  <= shift;
                            valid <= 1'b1;
                        end
                    end else cnt <= cnt + 1'b1;
                end
                default: state <= IDLE;
            endcase
        end
    end

endmodule
