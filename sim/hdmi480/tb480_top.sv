// tb480_top: holly_pvr (AW_HDMI480) behind the DDR3 arbiter, then the picture's way to the HDMI transmitter as in the
// core: gamma_fast, sys_top's scanlines and osd, hdmi480_out, the pins' registers and the clock pin's DDR register.
`default_nettype none
module tb480_top (
	input  logic        clk, rst, full, flip,
	input  logic        r_req, r_we,
	input  logic [12:0] r_addr,
	input  logic [31:0] r_wdata,
	output logic        r_ack,
	output logic [31:0] r_rdata,
	input  logic        c2_valid,
	output logic        c2_ready,
	input  logic [31:0] c2_data,
	output logic [21:0] nrm_ev,
	output logic        vblank, late,
	output logic [127:0] dbg,
	output logic [23:0] tx_d,
	output logic        tx_hs, tx_vs, tx_de, tx_h, tx_l,
	input  logic        ddr_busy,
	output logic [7:0]  ddr_burst,
	output logic [28:0] ddr_addr,
	input  logic [63:0] ddr_dout,
	input  logic        ddr_dout_ready,
	output logic        ddr_rd,
	output logic [63:0] ddr_din,
	output logic [7:0]  ddr_be,
	output logic        ddr_we
);
	logic [6:0] m_rd, m_we, m_busy, m_rvalid;
	logic [6:0][25:0] m_addr;
	logic [6:0][7:0] m_burst, m_be;
	logic [6:0][63:0] m_wdata;
	logic [63:0] m_rdata;
	logic ce_pix, hblank, hsync, vsync, field;
	logic [23:0] rgb;
	holly_pvr u_pvr (.clk, .rst, .rst_video(rst), .p240(1'b0), .swap(full), .filt(1'b0), .flip, .elastic(1'b0), .ta_late(1'b0),
		.spg_fast(1'b0), .lg_set(1'b0), .lg_off(1'b0), .lg_x('0), .lg_y('0), .lg_t15(1'b0), .lg_tc(1'b0), .lg_mdclr(), .lg_vbo(),
		.r_req, .r_we, .r_addr, .r_wdata, .r_ack, .r_rdata, .tw_valid(1'b0), .tw_ready(), .tw_data('0), .tw_last(1'b0),
		.c2_valid, .c2_ready, .c2_data, .nrm_ev, .snap_flip(), .snap_req(), .snap_busy(1'b0), .snap_merge(1'b0), .snap_hold(),
		.ce_pix, .hblank, .vblank, .hsync, .vsync, .field, .rgb,
		.m_rd, .m_we, .m_addr, .m_burst, .m_wdata, .m_be, .m_busy, .m_rvalid, .m_rdata, .dbg);
	assign late = u_pvr.sc_late;
	aw2d_ddrarb #(.N(7), .AW(26), .BASE(29'h400_0000)) u_arb (.clk, .rst, .wovr(7'd0), .rdhi('0), .flush(7'd0), .quiet(),
		.m_rd, .m_we, .m_addr, .m_burst, .m_wdata, .m_be, .m_busy, .m_rvalid, .m_rdata,
		.ddr_busy, .ddr_burst, .ddr_addr, .ddr_dout, .ddr_dout_ready, .ddr_rd, .ddr_din, .ddr_be, .ddr_we, .dbg());

	wire [21:0] gamma_bus;
	logic [10:0] gi = '0;               // gamma on, its tables written with 255 - v: the bench turns the picture back
	always_ff @(posedge clk) if (gi != 11'd768) gi <= gi + 11'd1;
	assign gamma_bus[20:0] = {clk, 1'b1, gi != 11'd768, gi[9:0], ~gi[7:0]};
	wire       ce2, vs2, hs2, de2, vs3, hs3, de3, vs4, hs4, de4;
	wire [7:0] r2, g2, b2;
	wire [23:0] d3, d4;
	assign ce2 = ce_pix;
	gamma_fast gf (.clk_vid(clk), .ce_pix, .gamma_bus, .HSync(hsync), .VSync(vsync), .HBlank(hblank), .VBlank(vblank),
		.DE(~(hblank | vblank)), .RGB_in(rgb), .HSync_out(hs2), .VSync_out(vs2), .HBlank_out(), .VBlank_out(), .DE_out(de2), .RGB_out({r2, g2, b2}));
	scanlines #(0) sl (.clk, .scanlines(2'd0), .din(de2 ? {r2, g2, b2} : 24'd0), .hs_in(hs2), .vs_in(vs2), .de_in(de2), .ce_in(ce2),
		.dout(d3), .hs_out(hs3), .vs_out(vs3), .de_out(de3), .ce_out());
	osd vga_osd (.clk_sys(clk), .io_osd(1'b0), .io_strobe(1'b0), .io_din(16'd0), .osd_status(), .clk_video(clk), .din(d3), .hs_in(hs3),
		.vs_in(vs3), .de_in(de3), .dout(d4), .hs_out(hs4), .vs_out(vs4), .de_out(de4));
	wire [23:0] d5;
	wire hs5, vs5, de5, ckh, ckl;
`ifdef AW_HDMI720
	logic [26:0] h720;                  // (as sys_top.v)
	always_ff @(posedge clk) h720 <= {hs4, vs4, de4, d4};
	assign {hs5, vs5, de5, d5} = h720;
	assign {ckh, ckl} = 2'b01;
`else
	hdmi480_out u_out (.clk, .ce(ce2), .d_in(d4), .hs_in(hs4), .vs_in(vs4), .de_in(de4), .d(d5), .hs(hs5), .vs(vs5), .de(de5), .ck_h(ckh), .ck_l(ckl));
`endif
	always_ff @(posedge clk) begin tx_d <= de5 ? ~d5 : d5; tx_hs <= hs5; tx_vs <= vs5; tx_de <= de5; tx_h <= ckh; tx_l <= ckl; end
endmodule
`default_nettype wire
