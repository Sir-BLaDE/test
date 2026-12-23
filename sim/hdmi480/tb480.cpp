// tb480.cpp: the 480p HDMI build's bench. Pictures are sent through holly_pvr as a game sends them; each is one whole-screen
// polygon whose red byte is the picture's number and whose green goes with the line, plus `load` more whole-screen ones to
// make drawing slow. The pins are sampled at the HDMI clock's rising edge. Checked for every frame: the CEA-861 480p raster,
// the black sides, one picture only in a frame, its lines (all 480, or the even ones doubled), and pictures in order.
// tb480 <mode> [frames] [load] [late]: light, heavy, heavyfull, flip, copy
#include "Vtb480_top.h"
#include "verilated.h"
#include "ddr3port.h"
#include <cstdio>
#include <cstring>
#include <string>
#include <vector>
#include <algorithm>
typedef uint32_t u32; typedef uint64_t u64;
#ifdef HD720
enum { W = 1280, H = 720, X0 = 160, X1 = 1120, HTOT = 1755, VTOT = 770, HFP = 110, HSW = 40, HBK = 365, VFP = 5, VSW = 5 };
#else
enum { W = 720, H = 480, X0 = 40, X1 = 680, HTOT = 858, VTOT = 525, HFP = 16, HSW = 62, HBK = 122, VFP = 9, VSW = 6 };
#endif
static Vtb480_top *t; static Ddr3Port ddr; static u64 clk_n; static u32 ev[22];
static u64 lates, maxDraw;
struct Frame { int bad, minR, maxR, half; u64 at; u32 crc; };
static std::vector<Frame> frames;
static std::vector<u32> img(W * H);
static int errs; static bool copyMode;
static u32 rasterBad, sampSkew;
static void fail(const char *s, long a, long b) { if (errs++ < 12) printf("  FAIL %s: %ld (want %ld)\n", s, a, b); }
static bool isFlip;
static void endFrame(int lines)
{
	static int nth = 0; nth++;
	if (nth < 3) return;                                    // the first ones: the raster starts in the middle
	if (lines != H) { rasterBad++; fail("active lines", lines, H); return; }
	Frame f = {0, 255, 0, 0, clk_n, 0};
	for (int y = 0; y < H; y++)
		for (int x = 0; x < W; x++) if ((x < X0 || x >= X1) && img[y * W + x]) f.bad++;
	if (f.bad) fail("side dots not black", f.bad, 0);
	if (copyMode)
	{
		auto src = [](int x, int y) { const u32 p = (x * 31 / 639) << 11 | (y * 63 / 479) << 5 | ((x ^ y) & 31);
			return ((p >> 11) << 3 | (p >> 13)) << 16 | (((p >> 5) & 63) << 2 | ((p >> 9) & 3)) << 8 | ((p & 31) << 3 | ((p >> 2) & 7)); };
		auto mean = [](u32 a, u32 b) { u32 r = 0; for (int k = 0; k < 24; k += 8) r |= ((((a >> k) & 255) + ((b >> k) & 255)) >> 1) << k; return r; };
		for (int y = 0; y < H; y++) for (int x = 0; x < X1 - X0; x++)
		{
			u32 w;
			if (H == 480) w = src(x, y);
			else
			{
				auto row = [&](int sx) { const int g = y / 3 * 2; return y % 3 == 0 ? src(sx, g) : y % 3 == 2 ? src(sx, g + 1) : mean(src(sx, g), src(sx, g + 1)); };
				const int g = x / 3 * 2; w = x % 3 == 0 ? row(g) : x % 3 == 2 ? row(g + 1) : mean(row(g), row(g + 1));
			}
			f.bad += img[y * W + x + X0] != w;
		}
		frames.push_back(f); return;
	}
	int same = 0, step = 0;
	for (int y = 0; y < H; y++)
	{
		for (int x = X0 + 4; x < X1 - 4; x += 7) { const int r = img[y * W + x] >> 16; f.minR = std::min(f.minR, r); f.maxR = std::max(f.maxR, r); }
		const int G = H / 240;
		if (y % G == 0) { const int a = (img[y * W + W / 2] >> 8) & 255, b = (img[(y + G - 1) * W + W / 2] >> 8) & 255; (a == b ? same : step)++; }
	}
	f.half = same == 240;
	if (frames.size() > 3 && (f.minR != f.maxR)) fail("two pictures in a frame", f.minR, f.maxR);
	// green is y / 2 or so: with every line drawn it is y's own (0.5 a line): checked against the polygon's slope
	if (f.maxR)
		for (int y = 4; y < H - 4; y++)
		{
			const int g = (img[y * W + W / 2] >> 8) & 255, yy = isFlip ? H - 1 - y : y;
			const int w = (yy * 255) / H;
			if (abs(g - w) > 2) { fail("line's green", g, w); break; }
		}
	frames.push_back(f);
}
static void sample()
{
	static int hs0, vs0, de0; static u64 dot, hsRise, vsRise, hsAtVs; static int x, y, lines; static bool any;
	const int hs = t->tx_hs, vs = t->tx_vs, de = t->tx_de;
	dot++;
	static u64 deRise, deFall, lineNo, lastDeLine;
	if (hs && !hs0)
	{
		if (hsRise && frames.size() && dot - hsRise != HTOT) fail("dots a line", dot - hsRise, HTOT);
		if (frames.size() && deFall > hsRise && dot - deFall != HFP) fail("front porch", dot - deFall, HFP);
		hsRise = dot; lineNo++;
	}
	if (!hs && hs0 && frames.size() && dot - hsRise != HSW) fail("hsync width", dot - hsRise, HSW);
	if (de && !de0) { if (frames.size() && dot - hsRise != HBK) fail("sync + back porch", dot - hsRise, HBK); x = 0; deRise = dot; }
	if (de) { if (x < W && y < H) img[y * W + x] = t->tx_d; x++; }
	if (!de && de0) { deFall = dot; if (frames.size() && x != W) fail("dots in a line's DE", x, W); y++; lastDeLine = lineNo; }
	if (vs && !vs0)
	{
		if (frames.size() && dot != hsRise) fail("vsync off the hsync edge", dot - hsRise, 0);
		if (vsRise && frames.size() && dot - vsRise != HTOT * VTOT) fail("dots a frame", dot - vsRise, HTOT * VTOT);
		if (frames.size() && lineNo - lastDeLine != VFP + 1) fail("vertical front porch + 1", lineNo - lastDeLine, VFP + 1);
		vsRise = dot; endFrame(y); y = 0;
	}
	if (!vs && vs0 && frames.size() && dot - vsRise != HTOT * VSW) fail("vsync width", dot - vsRise, HTOT * VSW);
	hs0 = hs; vs0 = vs; de0 = de;
}
static void tick()
{
	static int pin = 0; static u32 lastd; static int stable = 0;
	ddr.before();
	t->ddr_busy = ddr.busy; t->ddr_dout_ready = ddr.doutReady; t->ddr_dout = ddr.dout;
	t->clk = 0; t->eval();
	// (the second half of the last clock: the pin has the low half's value)
	{ const int p = t->tx_l; if (p && !pin) { if (stable < (HTOT == 1755 ? 1 : 2)) sampSkew++; sample(); } pin = p; }
	ddr.after(t->ddr_rd, t->ddr_we, t->ddr_addr, t->ddr_burst, t->ddr_din, t->ddr_be);
	t->clk = 1; t->eval();
	stable = (t->tx_d == lastd) ? stable + 2 : 2; lastd = t->tx_d;
	{ const int p = t->tx_h; if (p && !pin) { sampSkew++; sample(); } pin = p; }
	for (int b = 0; b < 22; b++) if ((t->nrm_ev >> b) & 1) ev[b]++;
	lates += t->late; maxDraw = std::max<u64>(maxDraw, ((u64)t->dbg[3] << 32 | t->dbg[2]) >> 24 & 0xffffff);
	t->r_req = 0; clk_n++;
}
static u32 reg(bool we, u32 a, u32 d)
{
	t->r_req = 1; t->r_we = we; t->r_addr = a; t->r_wdata = d; tick();
	for (int n = 0; n < 5000; n++) { if (t->r_ack) return t->r_rdata; tick(); }
	printf("register %03X never answered\n", a); exit(2);
}
static u32 fl(float f) { u32 u; memcpy(&u, &f, 4); return u; }
static std::vector<u32> scene(int n, int load)
{
	std::vector<u32> s;
	for (int k = 0; k <= load; k++)
	{
		const bool last = k == load;
		const u32 hdr[8] = { 0x80000002u, (7u << 29) | (1u << 23), (1u << 29) | (2u << 22), 0, 0, 0, 0, 0 };
		s.insert(s.end(), hdr, hdr + 8);
		const float X[4] = { 0, 640, 0, 640 }, Y[4] = { 0, 0, 480, 480 };
		for (int i = 0; i < 4; i++)
		{
			const u32 c = last ? 0xff000000u | (u32)(n & 255) << 16 | (i >= 2 ? 0xff00u : 0) : 0xff0000ffu;
			const u32 v[8] = { i == 3 ? 0xF0000000u : 0xE0000000u, fl(X[i]), fl(Y[i]), fl(1.f + 0.01f * k), 0, 0, c, 0 };
			s.insert(s.end(), v, v + 8);
		}
	}
	s.insert(s.end(), 8, 0u);
	return s;
}
static void send(const std::vector<u32> &s)
{
	for (size_t i = 0; i < s.size(); )
	{
		t->c2_valid = 1; t->c2_data = s[i]; t->clk = 0; t->eval();
		const bool took = t->c2_ready; tick(); if (took) i++;
	}
	t->c2_valid = 0;
}
int main(int argc, char **argv)
{
	const std::string mode = argc > 1 ? argv[1] : "light";
	const int N = argc > 2 ? atoi(argv[2]) : 16; int load = argc > 3 ? atoi(argv[3]) : 0, gameLate = argc > 4 ? atoi(argv[4]) : 0;
	t = new Vtb480_top; isFlip = mode == "flip"; copyMode = mode == "copy";
	t->full = mode == "heavyfull"; t->flip = isFlip;
	t->rst = 1; for (int i = 0; i < 10; i++) tick(); t->rst = 0; tick();
	reg(true, 0x0E8, 0); reg(true, 0x0D0, 0); reg(true, 0x0D8, 0x020C0359); reg(true, 0x0DC, 0x00280208); reg(true, 0x0CC, 0x00150208);
	if (copyMode)
	{
		auto map32 = [](u32 o) { o &= 0x7fffff; return (o & 3) | ((o & 0x3ffffc) << 1) | (((o >> 22) & 1) << 2); };
		for (int y = 0; y < 480; y++) for (int x = 0; x < 640; x++)
		{
			const u32 p = (x * 31 / 639) << 11 | (y * 63 / 479) << 5 | ((x ^ y) & 31), o = 0x200000 + y * 1280 + x * 2;
			ddr.wr8(0x39100000 + map32(o), p); ddr.wr8(0x39100000 + map32(o + 1), p >> 8);
		}
		reg(true, 0x050, 0x200000); reg(true, 0x05C, (1 << 20) | (479 << 10) | 319); reg(true, 0x044, 0x800005);
		while ((int)frames.size() < N) tick();
		const int bad = frames.back().bad;
		printf("%s copy: last frame %d dots wrong, late lines %llu, raster faults %d\n", bad || errs || lates ? "FAIL" : "PASS", bad, (unsigned long long)lates, errs);
		return bad || errs || lates;
	}
	reg(true, 0x044, 0x800005); reg(true, 0x020, 0x100000); reg(true, 0x128, 0x100000);
	reg(true, 0x144, 0x80000000); send(scene(1, load));
	int n = 1;
	while ((int)frames.size() < N)
	{
		while (t->vblank) tick(); while (!t->vblank) tick();
		// the game asks for the picture `late` percent of a frame after the vertical blank
		for (u64 till = clk_n + (u64)gameLate * 13513; clk_n < till; ) tick();
		const u32 a = (n & 1) ? 0x06A000 : 0x46A000, b = (n & 1) ? 0x46A000 : 0x06A000;
		reg(true, 0x050, a); reg(true, 0x054, a + 0x500); reg(true, 0x060, b);
		const u32 d0 = ev[2]; reg(true, 0x014, 1);
		for (u64 c = clk_n; ev[2] == d0 && clk_n - c < 8000000; ) tick();
		if (ev[2] == d0) { fail("no render done, picture", n, 0); break; }
		reg(true, 0x144, 0x80000000); send(scene(++n, load));
	}
	int shown = 0, half = 0, back = 0, prev = -1, first = 0, tot = 0;
	for (size_t i = 4; i < frames.size(); i++)
	{
		const Frame &f = frames[i]; tot++; half += f.half;
		if (prev >= 0 && f.maxR != prev) { shown++; if (f.maxR < prev) back++; } prev = f.maxR;
	}
	printf("  frames each picture stays:"); { int run = 1; for (size_t i = 5; i < frames.size(); i++) if (frames[i].maxR == frames[i-1].maxR) run++; else { printf(" %d", run); run = 1; } } printf("\n");
	if (back) fail("pictures going back", back, 0);
	if (lates) fail("late lines", lates, 0);
	if (sampSkew) fail("data moving at the clock's edge", sampSkew, 0);
	if (!shown) fail("no pictures", 0, 1);
	printf("%s %-9s load %d: %d frames, %d picture changes, %d with doubled lines, longest drawing %.2f of a frame, late lines %llu\n",
		errs ? "FAIL" : "PASS", mode.c_str(), load, tot, shown, half, maxDraw / 1351350.0, (unsigned long long)lates);
	FILE *o = fopen((mode + ".ppm").c_str(), "wb"); fprintf(o, "P6 %d %d 255\n", W, H);
	for (u32 p : img) { fputc(p >> 16, o); fputc(p >> 8, o); fputc(p, o); } fclose(o);
	return errs != 0;
}
