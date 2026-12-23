// aw720_scanout.sv: the scan-out of the 720p HDMI build (AW_HDMI720), in aw480_scanout.sv's place and with its ports.
// 1280 x 720 progressive, 1755 x 770 dots at 81 MHz, 59.94 Hz: the 16:9 frame of 720p with longer blanks, so that the dot
// clock is the core's own and a frame lasts what the machine's does (1,351,350 clocks): no PLL, no second clock domain,
// never a frame repeated or lost. The 640 x 480 picture is 960 x 720 in the middle, in its 4:3 shape: every two dots (and
// every two lines) make three, the first, the two's mean and the second.
// ce_pix is always high. The syncs are positive. half, flip, fb_base, ce_spg: as aw480_scanout.sv.
`default_nettype none
module aw720_scanout (
	input  logic        clk,            // 81 MHz
	input  logic        rst,
	input  logic [25:0] fb_base,
	input  logic        half,
	input  logic        flip,
	output logic        vbl_start,
	output logic        fld,
	output logic        late,
	output logic        ce_spg,

	output logic        ce_pix,
	output logic        hblank,
	output logic        vblank,
	output logic        hsync,
	output logic        vsync,
	output logic [23:0] rgb,

	output logic        mem_rd,
	output logic [25:0] mem_addr,
	output logic [7:0]  mem_burst,
	input  logic        mem_busy,
	input  logic        mem_rvalid,
	input  logic [63:0] mem_rdata
);
	localparam int HTOT = 1755, HWIN = 1280, HX0 = 160, HX1 = 1120, HS0 = 1390, HS1 = 1430;
	localparam int VTOT = 770, VACT = 720, VS0 = 724, VS1 = 729;    // (the vertical sync moves at HS0 of these lines)
	localparam int VLATCH = 758, VPRE = 759;

	assign ce_pix = 1'b1;
	logic [10:0] hc;
	logic [9:0]  vc;
	logic        eol, img_y, img_x;
	logic [1:0]  v3;                    // the line's place in its three
	logic [8:0]  sl;                    // the first of the two rows the three are made of
	logic [2:0]  spg_n;

	// line buffer: row n at (n & 7) * 512, 320 words of two dots
	logic        lb_we_q;
	logic [11:0] lb_wa_q, raddr;
	logic [47:0] lb_wd_q, rq;
	(* ramstyle = "M10K, no_rw_check" *) logic [47:0] lbuf [0:4095];
	always_ff @(posedge clk) begin
		if (lb_we_q) lbuf[lb_wa_q] <= lb_wd_q;
		rq <= lbuf[raddr];
	end

	logic [25:0] base;
	logic        hf, fl, fl_s;
	logic [8:0]  widx;
	logic [9:0]  fetch_line, nf, ndone;
	typedef enum logic [1:0] { F_IDLE, F_REQ, F_DATA } fst_t;
	fst_t fst;
	wire  [8:0]  r0  = fl ? 9'd479 - fetch_line[8:0] : fetch_line[8:0];
	wire  [8:0]  row = {r0[8:1], r0[0] & ~hf};

	always_ff @(posedge clk)
	begin
		vbl_start <= 1'b0;
		late <= 1'b0;
		spg_n <= (spg_n == 3'd5) ? 3'd0 : spg_n + 3'd1;
		ce_spg <= (spg_n == 3'd5);
		eol <= (hc == 11'(HTOT - 2));
		lb_we_q <= (fst == F_DATA) && mem_rvalid;
		lb_wa_q <= {fetch_line[2:0], widx};
		lb_wd_q <= {mem_rdata[55:32], mem_rdata[23:0]};

		case (fst)
			F_IDLE:
				if (nf < 10'd480 && ((vc >= 10'(VACT)) ? (vc >= 10'(VPRE) && nf < 10'd8) : (nf <= {1'b0, sl} + 10'd7)))
				begin
					fetch_line <= nf;
					nf <= nf + 10'd1;
					widx <= 9'd0;
					fst <= F_REQ;
				end
			F_REQ:
				if (!mem_busy) fst <= F_DATA;
			F_DATA:
				if (mem_rvalid)
				begin
					widx <= widx + 9'd1;
					if (widx == 9'd319)
					begin
						ndone <= ndone + 10'd1;
						fst <= F_IDLE;
					end
					else if (widx[5:0] == 6'd63)
						fst <= F_REQ;
				end
			default: fst <= F_IDLE;
		endcase

		hc <= eol ? 11'd0 : hc + 11'd1;
		if (eol)
		begin
			vc <= (vc == 10'(VTOT - 1)) ? 10'd0 : vc + 10'd1;
			if (vc == 10'(VTOT - 1))
			begin
				fl_s <= fl; fld <= !fld;
				v3 <= 2'd0; sl <= 9'd0;
			end
			else if (vc < 10'(VACT - 1))
			begin
				v3 <= (v3 == 2'd2) ? 2'd0 : v3 + 2'd1;
				if (v3 == 2'd2) sl <= sl + 9'd2;
			end
			if (vc == 10'(VACT - 1)) vbl_start <= 1'b1;
			if (vc == 10'(VLATCH) && fst == F_IDLE)
			begin
				base <= fb_base; hf <= half; fl <= flip;
				nf <= 10'd0; ndone <= 10'd0;
			end
		end
		if (hc == 11'd100 && vc < 10'(VACT) && ndone < {1'b0, sl} + 10'd2) late <= 1'b1;

		if (rst)
		begin
			hc <= 11'd0; vc <= 10'd0; fld <= 1'b0; spg_n <= 3'd0; eol <= 1'b0; v3 <= 2'd0; sl <= 9'd0;
			base <= fb_base; hf <= 1'b0; fl <= 1'b0; fl_s <= 1'b0;
			fst <= F_IDLE; nf <= 10'd480; ndone <= 10'd480;
		end
	end

	assign mem_rd = (fst == F_REQ);
	assign mem_addr = base | {8'd0, row, widx};
	assign mem_burst = 8'd64;

	// dot out: in the three clocks of a word both rows' words are read (c3 0, 1), then mixed, then the three dots go out
	function automatic [23:0] mean(input [23:0] a, input [23:0] b);
		logic [8:0] r, g, l;
		begin
			r = {1'b0, a[23:16]} + {1'b0, b[23:16]};
			g = {1'b0, a[15:8]} + {1'b0, b[15:8]};
			l = {1'b0, a[7:0]} + {1'b0, b[7:0]};
			mean = {r[8:1], g[8:1], l[8:1]};
		end
	endfunction
	logic [1:0]  c3;
	logic [8:0]  w;
	logic [47:0] ra, mix;
	wire  [23:0] d0 = fl_s ? mix[47:24] : mix[23:0];
	wire  [23:0] d1 = fl_s ? mix[23:0] : mix[47:24];
	always_ff @(posedge clk)
	begin
		if (hc == 11'(HX0 - 5)) begin c3 <= 2'd0; w <= fl_s ? 9'd319 : 9'd0; end
		else if (c3 == 2'd2) begin c3 <= 2'd0; w <= fl_s ? w - 9'd1 : w + 9'd1; end
		else c3 <= c3 + 2'd1;
		raddr <= {sl[2:1], c3[0], w};
		if (c3 == 2'd2) ra <= rq;
		if (c3 == 2'd0) mix <= (v3 == 2'd0) ? ra : (v3 == 2'd2) ? rq : {mean(ra[47:24], rq[47:24]), mean(ra[23:0], rq[23:0])};

		img_y <= vc < 10'(VACT);
		img_x <= hc >= 11'(HX0 - 1) && hc < 11'(HX1 - 1);
		hblank <= hc >= 11'(HWIN);
		vblank <= vc >= 10'(VACT);
		hsync <= hc >= 11'(HS0) && hc < 11'(HS1);
		if (hc == 11'(HS0)) vsync <= vc >= 10'(VS0) && vc < 10'(VS1);
		rgb <= !(img_x && img_y) ? 24'd0 : (c3 == 2'd1) ? d0 : (c3 == 2'd2) ? mean(d0, d1) : d1;
		if (rst) begin vsync <= 1'b0; c3 <= 2'd0; end
	end
endmodule
`default_nettype wire
