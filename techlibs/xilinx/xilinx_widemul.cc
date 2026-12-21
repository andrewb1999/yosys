/*
 *  yosys -- Yosys Open SYnthesis Suite
 *
 *  Permission to use, copy, modify, and/or distribute this software for any
 *  purpose with or without fee is hereby granted, provided that the above
 *  copyright notice and this permission notice appear in all copies.
 *
 *  THE SOFTWARE IS PROVIDED "AS IS" AND THE AUTHOR DISCLAIMS ALL WARRANTIES
 *  WITH REGARD TO THIS SOFTWARE INCLUDING ALL IMPLIED WARRANTIES OF
 *  MERCHANTABILITY AND FITNESS. IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR
 *  ANY SPECIAL, DIRECT, INDIRECT, OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES
 *  WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS, WHETHER IN AN
 *  ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION, ARISING OUT OF
 *  OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THIS SOFTWARE.
 *
 */

#include "kernel/yosys.h"
#include "kernel/sigtools.h"
#include "kernel/ff.h"
#include "kernel/ffinit.h"

USING_YOSYS_NAMESPACE
PRIVATE_NAMESPACE_BEGIN

// The low half of a wide product's operands (23 bits: unsigned in a DSP58's signed 27-bit A or 24-bit B), and the
// cascade's shift (PCIN >> 23, OPMODE Z = 101).
static const int LO = 23;

// A register stage: the bits of plain flops (a clock, an optional active-high enable, no reset, no initial value)
// holding a signal, all on one clock and enable.
struct Stage {
	SigSpec d, q;
	SigBit ce = State::S1;
	std::vector<std::pair<Cell *, int>> bits;
};

struct WideMulWorker {
	Module *module;
	SigMap sigmap;
	FfInitVals initvals;
	dict<SigBit, std::pair<Cell *, int>> ff_of_q;
	dict<Cell *, FfData> ffs;
	dict<SigBit, pool<Cell *>> readers;
	// Bits of output ports and kept wires: their registers stay in the fabric.
	pool<SigBit> visible;
	// The clock of the multiplier's registers.
	SigBit clock;
	// The flop bits to remove once every multiplier is built (taken by one, no other can take them).
	dict<Cell *, pool<int>> dropped;
	int built = 0;

	WideMulWorker(Module *module) : module(module), sigmap(module), initvals(&sigmap, module) {
		for (auto cell : module->cells()) {
			for (auto &conn : cell->connections())
				if (cell->input(conn.first))
					for (auto bit : sigmap(conn.second))
						if (bit.wire)
							readers[bit].insert(cell);
			if (!cell->is_builtin_ff() || cell->has_keep_attr())
				continue;
			FfData ff(&initvals, cell);
			if (!ff.has_clk || !ff.pol_clk || ff.has_arst || ff.has_srst || ff.has_sr || ff.has_aload ||
					ff.has_gclk || (ff.has_ce && !ff.pol_ce) || !ff.val_init.is_fully_undef())
				continue;
			ffs.emplace(cell, ff);
			SigSpec q = sigmap(ff.sig_q);
			for (int i = 0; i < GetSize(q); i++)
				ff_of_q[q[i]] = {cell, i};
		}
		for (auto wire : module->wires())
			if (wire->port_output || wire->get_bool_attribute(ID::keep))
				for (auto bit : sigmap(wire))
					visible.insert(bit);
	}

	// The flops holding `sig` (its constant bits aside), each bit read only by `reader`: a stage, or false.
	bool stage_before(const SigSpec &sig, Cell *reader, Stage &st) {
		st = Stage();
		bool any = false;
		for (auto bit : sigmap(sig)) {
			if (!bit.wire) {
				st.d.append(bit);
				st.q.append(bit);
				continue;
			}
			auto it = ff_of_q.find(bit);
			if (it == ff_of_q.end() || visible.count(bit) || readers[bit] != pool<Cell *>{reader} || taken(it->second))
				return false;
			const FfData &ff = ffs.at(it->second.first);
			SigBit ce = ff.has_ce ? sigmap(ff.sig_ce[0]) : SigBit(State::S1);
			if (!clock_ok(ff) || (any && ce != st.ce))
				return false;
			st.ce = ce;
			any = true;
			st.d.append(ff.sig_d[it->second.second]);
			st.q.append(bit);
			st.bits.push_back(it->second);
		}
		return any;
	}

	// The flops `sig` (all of it, wires only) feeds and nothing else does: a stage, or false.
	bool stage_after(const SigSpec &sig, Stage &st) {
		st = Stage();
		for (auto bit : sigmap(sig)) {
			if (!bit.wire || visible.count(bit) || GetSize(readers[bit]) != 1)
				return false;
			Cell *cell = *readers[bit].begin();
			if (!ffs.count(cell))
				return false;
			const FfData &ff = ffs.at(cell);
			SigSpec d = sigmap(ff.sig_d);
			int at = -1;
			for (int i = 0; i < GetSize(d); i++)
				if (d[i] == bit) {
					if (at >= 0)
						return false;
					at = i;
				}
			if (at < 0 || (ff.has_ce && sigmap(ff.sig_ce[0]) == bit) || taken({cell, at}))
				return false;
			SigBit ce = ff.has_ce ? sigmap(ff.sig_ce[0]) : SigBit(State::S1);
			if (!clock_ok(ff) || (!st.bits.empty() && ce != st.ce))
				return false;
			st.ce = ce;
			st.d.append(bit);
			st.q.append(sigmap(ff.sig_q[at]));
			st.bits.push_back({cell, at});
		}
		return true;
	}

	bool taken(const std::pair<Cell *, int> &bit) {
		return dropped.count(bit.first) && dropped.at(bit.first).count(bit.second);
	}

	bool clock_ok(const FfData &ff) {
		SigBit c = sigmap(ff.sig_clk[0]);
		if (clock == SigBit())
			clock = c;
		return c == clock;
	}

	// A DSP58 as versal_dsp_map.v sets one up (Vivado's settings): P = M, every register off but ADREG, CREG and
	// DREG, the unused C and D tied high.
	Cell *dsp58() {
		Cell *cell = module->addCell(NEW_ID, ID(DSP58));
		cell->set_bool_attribute(module->twines().add("\\xilinx_widemul"));
		dict<std::string, Const> params = {
			{"ACASCREG", Const(0)}, {"ADREG", Const(1)}, {"ALUMODEREG", Const(0)}, {"AMULTSEL", Const("A")},
			{"AREG", Const(0)}, {"AUTORESET_PATDET", Const("NO_RESET")}, {"AUTORESET_PRIORITY", Const("RESET")},
			{"A_INPUT", Const("DIRECT")}, {"BCASCREG", Const(0)}, {"BMULTSEL", Const("B")}, {"BREG", Const(0)},
			{"B_INPUT", Const("DIRECT")}, {"CARRYINREG", Const(0)}, {"CARRYINSELREG", Const(0)}, {"CREG", Const(1)},
			{"DREG", Const(1)}, {"DSP_MODE", Const("INT24")}, {"INMODEREG", Const(0)}, {"MASK", Const(State::S1, 58)},
			{"MREG", Const(0)}, {"OPMODEREG", Const(0)}, {"PATTERN", Const(State::S0, 58)},
			{"PREADDINSEL", Const("A")}, {"PREG", Const(0)}, {"RESET_MODE", Const("SYNC")},
			{"RND", Const(State::S0, 58)}, {"SEL_MASK", Const("MASK")}, {"SEL_PATTERN", Const("PATTERN")},
			{"USE_MULT", Const("MULTIPLY")}, {"USE_PATTERN_DETECT", Const("NO_PATDET")}, {"USE_SIMD", Const("ONE58")},
			{"USE_WIDEXOR", Const("FALSE")}, {"XORSIMD", Const("XOR24_34_58_116")},
		};
		for (auto &p : params)
			cell->setParam(RTLIL::escape_id(p.first), p.second);
		dict<std::string, Const> ports = {
			{"A", Const(State::S0, 34)}, {"B", Const(State::S0, 24)}, {"C", Const(State::S1, 58)},
			{"D", Const(State::S1, 27)}, {"OPMODE", Const::from_string("000000101")}, {"INMODE", Const(0, 5)},
			{"ALUMODE", Const(0, 4)}, {"CARRYINSEL", Const(0, 3)}, {"NEGATE", Const(0, 3)},
			{"ACIN", Const(0, 34)}, {"BCIN", Const(0, 24)}, {"PCIN", Const(0, 58)}, {"CARRYIN", Const(0, 1)},
			{"CARRYCASCIN", Const(0, 1)}, {"MULTSIGNIN", Const(0, 1)}, {"ASYNC_RST", Const(0, 1)},
			{"CEA1", Const(0, 1)}, {"CEA2", Const(0, 1)}, {"CEAD", Const(0, 1)}, {"CEALUMODE", Const(0, 1)},
			{"CEB1", Const(0, 1)}, {"CEB2", Const(0, 1)}, {"CEC", Const(0, 1)}, {"CECARRYIN", Const(0, 1)},
			{"CECTRL", Const(0, 1)}, {"CED", Const(0, 1)}, {"CEINMODE", Const(0, 1)}, {"CEM", Const(1, 1)},
			{"CEP", Const(1, 1)}, {"RSTA", Const(0, 1)}, {"RSTALLCARRYIN", Const(0, 1)}, {"RSTALUMODE", Const(0, 1)},
			{"RSTB", Const(0, 1)}, {"RSTC", Const(0, 1)}, {"RSTCTRL", Const(0, 1)}, {"RSTD", Const(0, 1)},
			{"RSTINMODE", Const(0, 1)}, {"RSTM", Const(0, 1)}, {"RSTP", Const(0, 1)},
		};
		for (auto &p : ports)
			cell->setPort(RTLIL::escape_id(p.first), p.second);
		cell->setPort(ID::CLK, clock == SigBit() ? SigBit(State::S0) : clock);
		cell->setPort(ID::P, module->addWire(NEW_ID, 58));
		return cell;
	}

	// The operand register: AREG (BREG) 1 on the A2 (B2) register, or 2 with the A1 (B1) register before it.
	static void reg(Cell *dsp, char port, const std::vector<SigBit> &ces) {
		std::string p(1, port);
		dsp->setParam(RTLIL::escape_id(p + "REG"), Const(GetSize(ces)));
		dsp->setParam(RTLIL::escape_id(p + "CASCREG"), Const(GetSize(ces)));
		if (GetSize(ces) == 1)
			dsp->setPort(RTLIL::escape_id("CE" + p + "2"), ces[0]);
		if (GetSize(ces) == 2) {
			dsp->setPort(RTLIL::escape_id("CE" + p + "1"), ces[0]);
			dsp->setPort(RTLIL::escape_id("CE" + p + "2"), ces[1]);
		}
	}

	static void out_reg(Cell *dsp, IdString param, IdString ce_port, SigBit ce) {
		dsp->setParam(param, Const(1));
		dsp->setPort(ce_port, ce);
	}

	void drop(const Stage &st, int from, int to) {
		for (int i = from; i < to; i++)
			dropped[st.bits[i].first].insert(st.bits[i].second);
	}

	void build(Cell *mul) {
		int w = mul->getParam(ID::Y_WIDTH).as_int();
		SigSpec x = mul->getPort(ID::A), y = mul->getPort(ID::B), out = sigmap(mul->getPort(ID::Y));
		bool xs = mul->getParam(ID::A_SIGNED).as_bool(), ys = mul->getParam(ID::B_SIGNED).as_bool();
		if (GetSize(x) > w)
			x = x.extract(0, w);
		if (GetSize(y) > w)
			y = y.extract(0, w);
		// The signed width each operand needs for the low w bits of the product; past 24 and 27 one DSP58 cannot
		// take them (mul2dsp then sums partial products in the fabric), up to 46 bits the three below can.
		int xw = GetSize(x) + (xs || GetSize(x) == w ? 0 : 1), yw = GetSize(y) + (ys || GetSize(y) == w ? 0 : 1);
		if (w <= 24 || w > 2 * LO || std::min(xw, yw) <= 24)
			return;
		x.extend_u0(w, xs);
		y.extend_u0(w, ys);
		int h = w - LO;

		// Registers around it, as Vivado takes them into its DSP58s: the operands' (both or neither), and the
		// product's chain of up to three.
		Stage sx, sy, s[3];
		clock = SigBit();
		bool in = stage_before(x, mul, sx) && stage_before(y, mul, sy);
		if (!in)
			clock = SigBit();
		int o = 0;
		SigSpec chain = out;
		while (o < 3 && stage_after(chain, s[o])) {
			chain = s[o].q;
			o++;
		}
		SigSpec xd = in ? sx.d : x, yd = in ? sy.d : y;
		bool all = in && o >= 3;

		log("  %s: %d-bit product of %d and %d bits, operands %sregistered, %d register%s after it%s\n", mul,
				w, GetSize(mul->getPort(ID::A)), GetSize(mul->getPort(ID::B)), in ? "" : "not ", o, o == 1 ? "" : "s",
				all ? " (all in the DSP58s)" : "");

		// lo: x[22:0] * y[22:0], cascading its A operand (x's low half) and product to mid
		Cell *lo = dsp58(), *mid = dsp58(), *hi = dsp58();
		lo->setPort(ID::A, {Const(0, 34 - LO), xd.extract(0, LO)});
		lo->setPort(ID::B, {Const(0, 24 - LO), yd.extract(0, LO)});
		if (in) {
			reg(lo, 'A', {sx.ce});
			reg(lo, 'B', {sy.ce});
		}
		SigSpec acout = module->addWire(NEW_ID, 34), pcout = module->addWire(NEW_ID, 58);
		lo->setPort(ID(ACOUT), acout);
		lo->setPort(ID(PCOUT), pcout);
		// mid: (lo >> 23) + x[22:0] * y[w-1:23]
		mid->setParam(ID(A_INPUT), Const("CASCADE"));
		mid->setPort(ID(ACIN), acout);
		mid->setPort(ID::B, {Const(0, 24 - h), yd.extract(LO, h)});
		if (in)
			reg(mid, 'B', {sy.ce});
		mid->setPort(ID(PCIN), pcout);
		mid->setPort(ID(OPMODE), Const::from_string("001010101"));
		// hi: y[22:0] * x[w-1:23]
		hi->setPort(ID::A, {Const(0, 34 - LO), yd.extract(0, LO)});
		hi->setPort(ID::B, {Const(0, 24 - h), xd.extract(LO, h)});
		SigSpec p_lo = lo->getPort(ID::P), p_mid = mid->getPort(ID::P), p_hi = hi->getPort(ID::P);

		if (all) {
			// The chain in the DSP58s (Vivado at latency 4): lo's product register the first stage, mid's
			// multiplier and product registers the first and second, hi (adding mid's product unshifted) its
			// operands delayed a stage, its multiplier and product registers the second and third. The low bits
			// leave lo after the first stage, through the other two in the fabric.
			out_reg(lo, ID(PREG), ID(CEP), s[0].ce);
			out_reg(mid, ID(MREG), ID(CEM), s[0].ce);
			out_reg(mid, ID(PREG), ID(CEP), s[1].ce);
			reg(hi, 'A', {sy.ce, s[0].ce});
			reg(hi, 'B', {sx.ce, s[0].ce});
			out_reg(hi, ID(MREG), ID(CEM), s[1].ce);
			out_reg(hi, ID(PREG), ID(CEP), s[2].ce);
			SigSpec pcout2 = module->addWire(NEW_ID, 58);
			mid->setPort(ID(PCOUT), pcout2);
			hi->setPort(ID(PCIN), pcout2);
			hi->setPort(ID(OPMODE), Const::from_string("000010101"));
			module->connect(s[0].q.extract(0, LO), p_lo.extract(0, LO));
			module->connect(s[2].q.extract(LO, h), p_hi.extract(0, h));
			drop(s[0], 0, w);
			drop(s[1], LO, w);
			drop(s[2], LO, w);
		} else {
			// The top bits' sum in the fabric. With a register after the product (Vivado at latencies 1 to 3) it
			// moves before the sum, into mid's and hi's product registers, the low bits' staying in the fabric.
			if (in) {
				reg(hi, 'A', {sy.ce});
				reg(hi, 'B', {sx.ce});
			}
			SigSpec sum = module->addWire(NEW_ID, h);
			module->addAdd(NEW_ID, p_mid.extract(0, h), p_hi.extract(0, h), sum);
			module->connect(out.extract(0, LO), p_lo.extract(0, LO));
			if (o >= 1) {
				out_reg(mid, ID(PREG), ID(CEP), s[0].ce);
				out_reg(hi, ID(PREG), ID(CEP), s[0].ce);
				module->connect(s[0].q.extract(LO, h), sum);
				drop(s[0], LO, w);
			} else {
				module->connect(out.extract(LO, h), sum);
			}
		}
		if (in) {
			drop(sx, 0, GetSize(sx.bits));
			drop(sy, 0, GetSize(sy.bits));
		}
		module->remove(mul);
		built++;
	}

	// The flops' bits taken into DSP58s go, the rest stay.
	void finish() {
		for (auto &it : dropped) {
			FfData &ff = ffs.at(it.first);
			std::vector<int> keep;
			for (int i = 0; i < ff.width; i++)
				if (!it.second.count(i))
					keep.push_back(i);
			if (!keep.empty())
				ff.slice(keep).emit();
			module->remove(it.first);
		}
	}
};

struct XilinxWidemulPass : public Pass {
	XilinxWidemulPass() : Pass("xilinx_widemul", "Versal: multipliers wider than a DSP58 as Vivado builds them") { }
	void help() override
	{
		//   |---v---|---v---|---v---|---v---|---v---|---v---|---v---|---v---|---v---|---v---|
		log("\n");
		log("    xilinx_widemul [selection]\n");
		log("\n");
		log("Maps each $mul whose product is 25 to 46 bits wide and whose operands both need\n");
		log("more than a DSP58's multiplier takes (27 by 24 bits, signed) to three DSP58s, as\n");
		log("Vivado maps them on Versal: the low halves' product (23 by 23 bits), cascaded\n");
		log("(PCOUT -> PCIN, shifted right by 23, and its A operand ACOUT -> ACIN) into the\n");
		log("one adding the first operand's low half times the second's high half, and the\n");
		log("second's low half times the first's high half, their low bits added in the\n");
		log("fabric. Plain registers on both operands (a clock, no reset, no initial value,\n");
		log("no keep) go in the DSP58s' operand registers, and the product's chain of such\n");
		log("registers, up to three, where Vivado puts them: the first into the product\n");
		log("registers before the sum (its low bits' staying in the fabric), or, with three\n");
		log("and the operands registered, all of them, the sum too, into the DSP58s. The\n");
		log("DSP58s carry the attribute xilinx_widemul, which xilinx_dsp leaves alone.\n");
		log("\n");
	}
	void execute(std::vector<std::string> args, RTLIL::Design *design) override
	{
		log_header(design, "Executing XILINX_WIDEMUL pass (wide multipliers on DSP58 cascades).\n");
		extra_args(args, 1, design);

		for (auto module : design->selected_modules()) {
			WideMulWorker worker(module);
			std::vector<Cell *> muls;
			for (auto cell : module->selected_cells())
				if (cell->type == ID($mul) && cell->get_string_attribute(ID(use_dsp)) != "no")
					muls.push_back(cell);
			for (auto mul : muls)
				worker.build(mul);
			worker.finish();
			if (worker.built)
				log("Built %d wide multipliers in %s.\n", worker.built, module);
		}
	}
} XilinxWidemulPass;

PRIVATE_NAMESPACE_END
