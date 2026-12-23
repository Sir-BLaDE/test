// hdmi480_out.sv: the 480p build's last stage before the HDMI transmitter's pins (sys_top.v, AW_HDMI480). The picture
// comes on the 81 MHz video clock, a dot every three clocks; the data are held for the three clocks and the 27 MHz dot
// clock is made in the pin's DDR register, high from the middle of the second clock to the end of the third: 50% duty,
// its rising edge 18.5 ns after the data change and 18.5 ns before the next change. No PLL output, no second clock domain.
`default_nettype none
module hdmi480_out (
	input  wire        clk,             // 81 MHz
	input  wire        ce,              // one clock a dot (any fixed place in the dot's three clocks)
	input  wire [23:0] d_in,
	input  wire        hs_in, vs_in, de_in,
	output reg  [23:0] d,
	output reg         hs, vs, de,
	output reg         ck_h, ck_l       // the DDR register's halves: high while clk is high, while it is low
);
	reg [1:0] ph = 2'd0;                // 0 the clock after ce
	always @(posedge clk)
	begin
		ph <= ce ? 2'd0 : (ph == 2'd2) ? 2'd0 : ph + 2'd1;
		if (ph == 2'd0) begin d <= d_in; hs <= hs_in; vs <= vs_in; de <= de_in; end
		// sys_top.v registers the data once more in the pins' cells and the DDR register takes ck_h and ck_l at the same
		// clock: the values set at ph 0 are on the clock pin in the dot's first clock, ph 1 its second, ph 2 its third
		ck_h <= (ph == 2'd2);
		ck_l <= (ph != 2'd0);
	end
endmodule
`default_nettype wire
