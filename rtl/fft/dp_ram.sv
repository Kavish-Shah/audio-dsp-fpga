// True dual-port RAM: two independent ports, each can read or write every clock.
// Synchronous read: the data for an address shows up one clock after the address.
// Written in the standard inference style so Gowin maps it onto block RAM.

module dp_ram #(
    parameter int WIDTH = 36,
    parameter int ADDR_W = 9
) (
    input  logic              clk,
    // port A
    input  logic              we_a,
    input  logic [ADDR_W-1:0] addr_a,
    input  logic [WIDTH-1:0]  din_a,
    output logic [WIDTH-1:0]  dout_a,
    // port B
    input  logic              we_b,
    input  logic [ADDR_W-1:0] addr_b,
    input  logic [WIDTH-1:0]  din_b,
    output logic [WIDTH-1:0]  dout_b
);

    logic [WIDTH-1:0] mem [0:(1 << ADDR_W) - 1];

    always_ff @(posedge clk) begin
        if (we_a) mem[addr_a] <= din_a;
        dout_a <= mem[addr_a];
    end

    always_ff @(posedge clk) begin
        if (we_b) mem[addr_b] <= din_b;
        dout_b <= mem[addr_b];
    end

endmodule
