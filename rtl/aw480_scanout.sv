// aw480_scanout.sv: the scan-out of the 480p HDMI build (AW_HDMI480), in aw2d_scanout.sv's place and with its ports.
// 720 x 480 progressive, 858 x 525 dots at 27 MHz (81 MHz / 3), 59.94 Hz: CEA-861 VIC 2 / 3, which any HDMI input that
// takes 480p shows with no scaler in the FPGA. The 640 x 480 picture is in the middle, 40 black dots at each side.
// hblank is the 720 dot window's (the data enable), the syncs are positive (Main_MiSTer has the ADV7513 invert them).
// A frame lasts what a 480i field of aw2d_scanout.sv lasts on average (450,450 dots of 27 MHz), so the machine's
// vertical blank keeps its rate. `ce_spg` is the 13.5 MHz tick the sync generator of holly_pvr.sv counts.
//   half = 0: row n of the frame buffer on line n
//   half = 1: only the even rows hold this picture: each is shown on two lines
// fb_base, half and flip are taken together a few lines before the first one is fetched, so a frame is all of one buffer.
// Lines are fetched up to seven ahead (222 us; the 480i scan-out's three lines are 190 us) into an eight-line buffer.
`default_nettype none
module aw480_scanout (
	input  logic        clk,            // 81 MHz
	input  logic        rst,
	input  logic [25:0] fb_base,        // the frame buffer shown (DDR3 word address)
	input  logic        half,
	input  logic        flip,           // the picture turned 180 degrees
	output logic        vbl_start,      // one clock, at the first vblank line
	output logic        fld,            // toggles every frame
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
	localparam int HTOT = 858, HWIN = 720, HX0 = 40, HX1 = 680, HS0 = 736, HS1 = 798;
	localparam int VTOT = 525, VACT = 480, VS0 = 488, VS1 = 494;   // the vertical sync starts and ends with a horizontal
	                                                                // one: at HS0 of these lines (9 lines, 6, 30)
	localparam int VLATCH = VTOT - 6, VPRE = VTOT - 5;

	logic [1:0]  cdiv;
	logic [9:0]  hc, vc;
	wire         tick = (cdiv == 2'd2);
	logic        spg_t;

	// line buffer: line n at (n & 7) * 512, 320 beats of two pixels
	logic        lb_we_q;
	logic [11:0] lb_wa_q, raddr;
	logic [47:0] lb_wd_q, rq;
	(* ramstyle = "M10K, no_rw_check" *) logic [47:0] lbuf [0:4095];
	always_ff @(posedge clk) begin
		if (lb_we_q) lbuf[lb_wa_q] <= lb_wd_q;
		rq <= lbuf[raddr];
	end

	logic [25:0] base;
	logic        hf, fl;                // the frame being fetched; its last line is fetched before the next is taken, and
	logic        fl_s;                  // the pixels' order is the shown frame's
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
		ce_spg <= tick && spg_t;
		lb_we_q <= (fst == F_DATA) && mem_rvalid;
		lb_wa_q <= {fetch_line[2:0], widx};
		lb_wd_q <= {mem_rdata[55:32], mem_rdata[23:0]};
		cdiv <= tick ? 2'd0 : cdiv + 2'd1;

		case (fst)
			F_IDLE:
				if (nf < 10'(VACT) && ((vc >= 10'(VACT)) ? (vc >= 10'(VPRE) && nf < 10'd7) : (nf <= vc + 10'd7)))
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

		if (tick)
		begin
			spg_t <= !spg_t;
			if (hc == 10'(HTOT - 1))
			begin
				hc <= 10'd0;
				vc <= (vc == 10'(VTOT - 1)) ? 10'd0 : vc + 10'd1;
				if (vc == 10'(VTOT - 1)) begin fl_s <= fl; fld <= !fld; end
				if (vc == 10'(VACT - 1)) vbl_start <= 1'b1;
				if (vc == 10'(VLATCH) && fst == F_IDLE)
				begin
					base <= fb_base; hf <= half; fl <= flip;
					nf <= 10'd0; ndone <= 10'd0;
				end
				if ((vc == 10'(VTOT - 1) || vc < 10'(VACT - 1)) && ndone <= ((vc == 10'(VTOT - 1)) ? 10'd0 : vc + 10'd1))
					late <= 1'b1;
			end
			else
				hc <= hc + 10'd1;
		end

		if (rst)
		begin
			hc <= 10'd0; vc <= 10'd0; fld <= 1'b0; spg_t <= 1'b0; cdiv <= 2'd0;
			base <= fb_base; hf <= 1'b0; fl <= 1'b0; fl_s <= 1'b0;
			fst <= F_IDLE; nf <= 10'(VACT); ndone <= 10'(VACT);
		end
	end

	assign mem_rd = (fst == F_REQ);
	assign mem_addr = base | {8'd0, row, widx};   // (base is a multiple of 2^18)
	assign mem_burst = 8'd64;

	// pixel out: hc settles after a tick, the address is registered a clock later, the RAM's word the next, the third
	// clock is the tick
	wire  [9:0]  hx = hc - 10'(HX0);
	wire  [9:0]  hp = fl_s ? 10'd639 - hx : hx;
	always_ff @(posedge clk)
	begin
		raddr <= {vc[2:0], hp[9:1]};
		ce_pix <= tick;
		if (tick)
		begin
			hblank <= hc >= 10'(HWIN);
			vblank <= vc >= 10'(VACT);
			hsync <= (hc >= 10'(HS0)) && (hc < 10'(HS1));
			if (hc == 10'(HS0)) vsync <= (vc >= 10'(VS0)) && (vc < 10'(VS1));
			rgb <= (hc >= 10'(HX0) && hc < 10'(HX1) && vc < 10'(VACT)) ? (hp[0] ? rq[47:24] : rq[23:0]) : 24'd0;
		end
		if (rst) vsync <= 1'b0;
	end
endmodule
`default_nettype wire
