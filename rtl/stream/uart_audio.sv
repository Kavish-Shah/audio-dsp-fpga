// USB audio input: serial line in -> 16-bit samples out.
// uart_rx turns the line into bytes; sample_assembler pairs bytes into samples.

module uart_audio #(
    parameter int CLKS_PER_BIT = 27      // 27 MHz / 1 Mbaud
) (
    input  logic               clk,
    input  logic               rst,
    input  logic               rx,
    output logic signed [15:0] sample,
    output logic               sample_valid
);

    logic [7:0] byte_data;
    logic       byte_valid;

    uart_rx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_rx (
        .clk(clk), .rst(rst), .rx(rx), .data(byte_data), .valid(byte_valid)
    );

    sample_assembler u_asm (
        .clk(clk), .rst(rst), .byte_in(byte_data), .byte_valid(byte_valid),
        .sample(sample), .sample_valid(sample_valid)
    );

endmodule
