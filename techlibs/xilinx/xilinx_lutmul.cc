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
#include "kernel/yosys.h"
#include "kernel/sigtools.h"
#include "kernel/macc.h"
#include "libs/bigint/BigIntegerLibrary.hh"

USING_YOSYS_NAMESPACE
PRIVATE_NAMESPACE_BEGIN

// A summand: a number, or a partial product row (a number ANDed with one bit).
// Bit offset + i is x[i] & y[i], those above are the top bit again (is_signed)
// or zero, those below are zero.
struct Operand
{
	int offset = 0;
	SigSpec x, y;
	bool is_signed = false;
	bool negate = false;
	int depth = 0;         // carry chains up to here
	BigInteger low, high;  // its value's range, before negate

	int end() const { return offset + GetSize(x); }
	std::pair<SigBit, SigBit> bit(int pos) const
	{
		if (pos >= end() && is_signed && GetSize(x))
			pos = end() - 1;
		if (pos < offset || pos >= end())
			return {State::S0, State::S1};
		return {x[pos - offset], y[pos - offset]};
	}
};

struct LutMulWorker
{
	Module *module;
	int width;
	std::string src;
	int letters = 0, chains = 0;

	LutMulWorker(Module *module, int width, const std::string &src) : module(module), width(width), src(src) {}

	static BigInteger power(int n)
	{
		BigInteger v = 1;
		for (int i = 0; i < n; i++)
			v *= 2;
		return v;
	}

	// Bits that hold every value in the range (two's complement if it has
	// negative ones)
	static int range_width(const BigInteger &low, const BigInteger &high)
	{
		int n = 0;
		BigInteger top = 1; // 2^n
		if (low >= 0) {
			for (; high >= top; n++)
				top *= 2;
			return n;
		}
		for (; high >= top || low < -top; n++)
			top *= 2;
		return n + 1;
	}

	Operand number(SigSpec sig, bool is_signed, int offset = 0)
	{
		Operand op;
		if (offset >= width || GetSize(sig) == 0)
			return op;
		int n = GetSize(sig);
		op.low = is_signed ? -power(offset + n - 1) : BigInteger(0);
		op.high = is_signed ? power(offset + n - 1) - power(offset) : power(offset + n) - power(offset);
		op.is_signed = is_signed;
		int skip = 0;
		while (skip < n && sig[skip] == State::S0)
			skip++;
		op.offset = offset + skip;
		op.x = sig.extract(skip, n - skip);
		if (op.offset < width && op.end() > width)
			op.x = op.x.extract(0, width - op.offset);
		if (op.offset >= width)
			op.x = SigSpec();
		op.y = SigSpec(State::S1, GetSize(op.x));
		return op;
	}

	Operand row(SigSpec sig, bool is_signed, SigBit select, int offset)
	{
		Operand op = number(sig, is_signed, offset);
		op.y = SigSpec(select, GetSize(op.x));
		return op;
	}

	// One chain, or none if the two do not overlap. Each of its LUTs takes
	// both operands' bits, ANDs included, on its four inputs.
	Operand add(Operand a, Operand b)
	{
		Operand sum;
		if (a.negate && b.negate) {
			a.negate = b.negate = false;
			sum.negate = true;
		}
		if (a.negate)
			std::swap(a, b);
		if (!b.negate && a.offset > b.offset)
			std::swap(a, b);

		sum.low = a.low + (b.negate ? -b.high : b.low);
		sum.high = a.high + (b.negate ? -b.low : b.high);
		sum.is_signed = sum.low < 0;
		sum.offset = std::min(a.offset, b.offset);
		int end = std::min(width, range_width(sum.low, sum.high));
		if (GetSize(a.x) == 0 && !b.negate)
			sum.offset = b.offset;

		// Below b, a's bits are the sum's
		int start = std::min(b.offset, end);
		for (int i = sum.offset; i < start; i++) {
			auto [x, y] = a.bit(i);
			sum.x.append(y == State::S1 ? x : SigBit(module->And(NEW_ID, x, y, false, src)));
		}

		sum.depth = std::max(a.depth, b.depth);
		if (!b.negate && !a.is_signed && a.end() <= start) {
			for (int i = start; i < end; i++) {
				auto [x, y] = b.bit(i);
				sum.x.append(y == State::S1 ? x : SigBit(module->And(NEW_ID, x, y, false, src)));
			}
		} else if (start < end) {
			sum.depth++;
			// A top bit above both is the carry out of the one below
			bool carry_out = !b.negate && !a.is_signed && !b.is_signed && end - 1 >= std::max(a.end(), b.end());
			int n = end - start - (carry_out ? 1 : 0);
			SigSpec in[4];
			for (int i = start; i < start + n; i++) {
				auto [ax, ay] = a.bit(i);
				auto [bx, by] = b.bit(i);
				in[0].append(ax);
				in[1].append(ay);
				in[2].append(bx);
				in[3].append(by);
			}
			// O51 = p ^ c, O52 = g | (p & c); c on I4 (arith_versal_map.v)
			Const::Builder init;
			for (int i = 0; i < n; i++)
				for (int k = 0; k < 64; k++) {
					bool va = (k & 3) == 3, vb = ((k & 12) == 12) != b.negate, c = k & 16;
					bool p = va != vb, g = va && vb;
					init.push_back((k & 32 ? g || (p && c) : p != c) ? State::S1 : State::S0);
				}
			Cell *cell = module->addCell(NEW_ID, module->design->twines().add("$__versal_carry"));
			cell->set_src_attribute(src);
			cell->setParam(ID::WIDTH, n);
			cell->setParam(ID::INIT, init.build());
			cell->setPort(ID(I0), in[0]);
			cell->setPort(ID(I1), in[1]);
			cell->setPort(ID(I2), in[2]);
			cell->setPort(ID(I3), in[3]);
			cell->setPort(ID::CI, b.negate ? State::S1 : State::S0);
			Wire *y = module->addWire(NEW_ID, n), *co = module->addWire(NEW_ID, n);
			cell->setPort(ID::Y, y);
			cell->setPort(ID::CO, co);
			sum.x.append(y);
			if (carry_out)
				sum.x.append(SigBit(co, n - 1));
			letters += n;
			chains++;
		}
		sum.y = SigSpec(State::S1, GetSize(sum.x));
		return sum;
	}

	// All of them in LUT compressors (maccmap's) and one chain
	Operand compress(const std::vector<Operand> &ops)
	{
		Operand sum;
		for (auto &op : ops) {
			sum.low += op.negate ? -op.high : op.low;
			sum.high += op.negate ? -op.low : op.high;
		}
		sum.is_signed = sum.low < 0;
		int n = std::min(width, range_width(sum.low, sum.high));

		// A bit that counts negative, a signed operand's top one or a negated
		// operand's others, is -x * 2^i = !x * 2^i - 2^i: no sign extension,
		// and the -2^i of all in one constant.
		Macc macc;
		Const offset(State::S0, n);
		for (auto &op : ops) {
			SigSpec sig(State::S0, std::min(op.offset, n));
			for (int i = op.offset; i < std::min(op.end(), n); i++) {
				auto [x, y] = op.bit(i);
				SigBit bit = y == State::S1 ? x : SigBit(module->And(NEW_ID, x, y, false, src));
				if ((op.is_signed && i == op.end() - 1 && op.end() < n) != op.negate) {
					bit = bit == State::S0 ? SigBit(State::S1) : bit == State::S1 ? SigBit(State::S0) :
							SigBit(module->Not(NEW_ID, bit, false, src));
					Const weight(State::S0, n);
					weight.set(i, State::S1);
					offset = const_sub(offset, weight, false, false, n);
				}
				sig.append(bit);
			}
			macc.terms.push_back({sig, SigSpec(), false, false});
		}
		macc.terms.push_back({offset, SigSpec(), false, false});
		macc.optimize(n);

		Cell *cell = module->addCell(NEW_ID, ID($macc_v2));
		cell->set_src_attribute(src);
		macc.to_cell(cell);
		cell->setPort(ID::Y, module->addWire(NEW_ID, n));
		cell->fixup_parameters();
		sum.x = cell->getPort(ID::Y);
		sum.y = SigSpec(State::S1, n);
		return sum;
	}

	// Neighbours, so that each chain starts where its upper operand does
	std::vector<Operand> add_pairs(const std::vector<Operand> &ops)
	{
		std::vector<Operand> sums;
		for (int i = 0; i < GetSize(ops); i += 2)
			sums.push_back(i + 1 < GetSize(ops) ? add(ops[i], ops[i + 1]) : ops[i]);
		return sums;
	}

	// The non-zero digits of a constant, plain or, if they are fewer, with
	// negative ones (non-adjacent form)
	static std::vector<std::pair<int, bool>> digits(const Const &value, bool is_signed)
	{
		std::vector<std::pair<int, bool>> plain, naf;
		int n = GetSize(value);
		auto bit = [&](int i) { return i < n ? value[i] == State::S1 : is_signed && value[n - 1] == State::S1; };
		for (int i = 0; i < n; i++)
			if (bit(i))
				plain.push_back({i, is_signed && i == n - 1});
		bool carry = false;
		for (int i = 0; i <= n; i++) {
			bool one = bit(i) != carry;
			carry = one ? bit(i + 1) : bit(i) && carry;
			if (one)
				naf.push_back({i, carry});
		}
		return GetSize(naf) < GetSize(plain) ? naf : plain;
	}

	// A product's rows, one for each bit of the narrower, or digit of the
	// constant, operand
	std::vector<Operand> rows(SigSpec a, SigSpec b, bool is_signed)
	{
		std::vector<Operand> ops;
		if (a.is_fully_const() || (!b.is_fully_const() && GetSize(a) < GetSize(b)))
			std::swap(a, b);
		if (b.is_fully_const()) {
			for (auto [i, negative] : digits(b.as_const(), is_signed)) {
				ops.push_back(number(a, is_signed, i));
				ops.back().negate = negative;
			}
		} else {
			for (int i = 0; i < GetSize(b); i++) {
				ops.push_back(row(a, is_signed, b[i], i));
				if (b[i] == State::S0)
					ops.pop_back();
				else
					ops.back().negate = is_signed && i == GetSize(b) - 1;
			}
		}
		ops.erase(std::remove_if(ops.begin(), ops.end(), [](const Operand &op) { return GetSize(op.x) == 0; }), ops.end());
		return ops;
	}

	SigSpec sum(const Macc &macc, bool area)
	{
		// Each product's rows two by two, and the addends
		std::vector<std::vector<Operand>> terms;
		int count = 0;
		for (auto &term : macc.terms) {
			std::vector<Operand> ops;
			if (GetSize(term.in_b))
				ops = rows(term.in_a, term.in_b, term.is_signed);
			else if (Operand op = number(term.in_a, term.is_signed); GetSize(op.x))
				ops.push_back(op);
			for (auto &op : ops)
				op.negate ^= term.do_subtract;
			ops = add_pairs(ops);
			count += GetSize(ops);
			if (!ops.empty())
				terms.push_back(ops);
		}
		if (terms.empty())
			return SigSpec(State::S0, width);

		// A chain takes as long as two levels of LUTs. Up to four sums need two
		// more chains at most, which no compressors beat; above, those are
		// faster, but larger.
		Operand total;
		if (count > 4 && !area) {
			std::vector<Operand> all;
			for (auto &ops : terms)
				all.insert(all.end(), ops.begin(), ops.end());
			total = compress(all);
		} else {
			std::vector<Operand> sums;
			for (auto &ops : terms) {
				while (GetSize(ops) > 1)
					ops = add_pairs(ops);
				sums.push_back(ops.front());
			}
			// The shallowest two first
			while (GetSize(sums) > 1) {
				std::stable_sort(sums.begin(), sums.end(), [](const Operand &a, const Operand &b) {
					return a.depth != b.depth ? a.depth > b.depth : a.end() > b.end();
				});
				Operand a = sums.back();
				sums.pop_back();
				Operand b = sums.back();
				sums.pop_back();
				sums.push_back(add(a, b));
			}
			total = sums.front();
			if (total.negate || total.y != SigSpec(State::S1, GetSize(total.y)))
				total = add(Operand(), total);
		}
		SigSpec y;
		for (int i = 0; i < width; i++)
			y.append(total.bit(i).first);
		return y;
	}
};

struct XilinxLutmulPass : public Pass {
	XilinxLutmulPass() : Pass("xilinx_lutmul", "multipliers on Versal carry chains") { }
	void help() override
	{
		//   |---v---|---v---|---v---|---v---|---v---|---v---|---v---|---v---|---v---|---v---|
		log("\n");
		log("    xilinx_lutmul [options] [selection]\n");
		log("\n");
		log("Maps $mul, and $macc with a product, to Versal carry chains. A LUT6CY has four\n");
		log("inputs next to its carry: enough for a bit of two partial product rows, their\n");
		log("ANDs included, so that a first level of chains halves the rows. Up to four of\n");
		log("their sums (addends included) go in further chains, two by two; more than four\n");
		log("in LUT compressors and one last chain. A constant operand is taken by its\n");
		log("non-zero digits, negative ones if that makes them fewer.\n");
		log("\n");
		log("    -area\n");
		log("        use chains only: fewer LUTs, but slower above 8 bits\n");
		log("\n");
		log("    -min <n>\n");
		log("        leave alone products whose narrower operand has fewer bits (default: 2)\n");
		log("\n");
	}
	void execute(std::vector<std::string> args, RTLIL::Design *design) override
	{
		log_header(design, "Executing XILINX_LUTMUL pass (multipliers on Versal carry chains).\n");
		int min_width = 2;
		bool area = false;
		size_t argidx;
		for (argidx = 1; argidx < args.size(); argidx++) {
			if (args[argidx] == "-area") {
				area = true;
				continue;
			}
			if (args[argidx] == "-min" && argidx + 1 < args.size()) {
				min_width = std::stoi(args[++argidx]);
				continue;
			}
			break;
		}
		extra_args(args, argidx, design);

		for (auto module : design->selected_modules())
			for (auto cell : module->selected_cells()) {
				if (!cell->type.in(ID($mul), ID($macc), ID($macc_v2)) || cell->has_keep_attr())
					continue;
				int width = GetSize(cell->getPort(ID::Y));
				Macc macc;
				if (cell->type == ID($mul))
					macc.terms.push_back({cell->getPort(ID::A), cell->getPort(ID::B),
							cell->getParam(ID::A_SIGNED).as_bool() && cell->getParam(ID::B_SIGNED).as_bool(), false});
				else
					macc.from_cell(cell);
				macc.optimize(width);

				bool wide = false, undef = false;
				for (auto &term : macc.terms) {
					wide |= std::min(GetSize(term.in_a), GetSize(term.in_b)) >= min_width;
					for (auto &sig : {term.in_a, term.in_b})
						for (auto bit : sig)
							undef |= bit == State::Sx || bit == State::Sz;
				}
				if (!wide || undef)
					continue;

				LutMulWorker worker(module, width, cell->get_src_attribute());
				SigSpec y = worker.sum(macc, area);
				log("Built %s.%s: %d carry chains of its own, %d LUTs in them.\n", module, cell, worker.chains, worker.letters);
				module->connect(cell->getPort(ID::Y), y);
				module->remove(cell);
			}
	}
} XilinxLutmulPass;

PRIVATE_NAMESPACE_END
