// DVI-over-HDMI transmitter for Gowin GW2A/GW2AR.
//
// Per pixel: three TMDS encoders make 10-bit symbols (blue, green, red), plus a
// fixed 5-high/5-low pattern for the clock channel. Each 10-bit symbol is then
// shifted out serially by an OSER10 (10:1 serializer) and driven off-chip as a
// differential pair by ELVDS_OBUF.
//
//   pix_clk = 25.2 MHz  (one symbol per lane per clock)
//   ser_clk = 126 MHz   (5x pix_clk; OSER10 uses both edges -> 10 bits per pix_clk)
//
// OSER10 and ELVDS_OBUF are Gowin primitives, so this file is synthesis-only;
// the encoders are verified separately in simulation.

module hdmi_tx (
    input  logic       pix_clk,
    input  logic       ser_clk,
    input  logic       rst,         // synchronous to pix_clk, active-high
    input  logic       de,
    input  logic       hsync,
    input  logic       vsync,
    input  logic [7:0] r,
    input  logic [7:0] g,
    input  logic [7:0] b,
    output logic       tmds_clk_p,
    output logic       tmds_clk_n,
    output logic [2:0] tmds_d_p,
    output logic [2:0] tmds_d_n
);

    // sym[0] = blue, sym[1] = green, sym[2] = red, sym[3] = clock lane
    logic [3:0][9:0] sym;

    tmds_encoder u_enc_b (.clk(pix_clk), .rst(rst), .de(de), .d(b), .c({vsync, hsync}), .q(sym[0]));
    tmds_encoder u_enc_g (.clk(pix_clk), .rst(rst), .de(de), .d(g), .c(2'b00),          .q(sym[1]));
    tmds_encoder u_enc_r (.clk(pix_clk), .rst(rst), .de(de), .d(r), .c(2'b00),          .q(sym[2]));
    assign sym[3] = 10'b0000011111;  // TMDS clock: one cycle per symbol

    logic [3:0] ser;  // serialized bit streams

    for (genvar i = 0; i < 4; i++) begin : g_ser
        OSER10 #(
            .GSREN ("false"),
            .LSREN ("true")
        ) u_oser (
            .Q    (ser[i]),
            .D0   (sym[i][0]), .D1(sym[i][1]), .D2(sym[i][2]), .D3(sym[i][3]), .D4(sym[i][4]),
            .D5   (sym[i][5]), .D6(sym[i][6]), .D7(sym[i][7]), .D8(sym[i][8]), .D9(sym[i][9]),
            .PCLK (pix_clk),
            .FCLK (ser_clk),
            .RESET(rst)
        );
    end

    ELVDS_OBUF u_obuf_clk (.I(ser[3]), .O(tmds_clk_p), .OB(tmds_clk_n));

    for (genvar i = 0; i < 3; i++) begin : g_obuf
        ELVDS_OBUF u_obuf (.I(ser[i]), .O(tmds_d_p[i]), .OB(tmds_d_n[i]));
    end

endmodule
