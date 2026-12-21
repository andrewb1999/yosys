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

USING_YOSYS_NAMESPACE
PRIVATE_NAMESPACE_BEGIN

// A LUT (or INV) as its truth table and inputs.
struct Lut {
	Cell *cell;
	Const init;
	std::vector<SigBit> ins;
};

// A carry LUT's bit inputs I0..I3 (I4 is its carry-in, left alone), and a LUT1..LUT4's inputs.
static const IdString cy_pins[4] = {ID(I0), ID(I1), ID(I2), ID(I3)};

// The new I0..I3 of a LUT6CY whose inputs `old` hold `n` once `lut` (driving n) is absorbed: the other inputs on their
// pins, the LUT's on the free ones (the absorbed net's and the tied-off ones), the rest tied high. False if they do
// not fit in four.
static bool absorbed_pins(const std::vector<SigBit> &old, SigBit n, const Lut &lut, std::vector<SigBit> &pins)
{
	pins = old;
	for (auto &p : pins)
		if (p == n || !p.wire)
			p = State::Sx;
	for (auto bit : lut.ins) {
		if (!bit.wire || std::find(pins.begin(), pins.end(), bit) != pins.end())
			continue;
		auto free = std::find(pins.begin(), pins.end(), SigBit(State::Sx));
		if (free == pins.end())
			return false;
		*free = bit;
	}
	for (auto &p : pins)
		if (p == State::Sx)
			p = State::S1;
	return true;
}

// The LUT6CY's INIT (two 5-input tables of I0..I4: O51 the low half, O52 the high) on the new pins, `lut` computing n.
static Const absorbed_init(const Const &init, const std::vector<SigBit> &old, SigBit n, const Lut &lut,
		const std::vector<SigBit> &pins)
{
	Const out(State::S0, 64);
	for (int a = 0; a < 16; a++) {
		dict<SigBit, bool> val;
		for (int k = 0; k < 4; k++)
			if (pins[k].wire)
				val[pins[k]] = (a >> k) & 1;
		int li = 0;
		for (int j = 0; j < GetSize(lut.ins); j++) {
			SigBit b = lut.ins[j];
			bool v = b.wire ? val.at(b) : b == State::S1;
			li |= v << j;
		}
		bool lv = lut.init[li] == State::S1;
		int oi = 0;
		for (int k = 0; k < 4; k++) {
			bool v = old[k] == n ? lv : old[k].wire ? val.at(old[k]) : old[k] == State::S1;
			oi |= v << k;
		}
		for (int h = 0; h < 2; h++)
			for (int c = 0; c < 2; c++)
				out.set(h * 32 + c * 16 + a, init[h * 32 + c * 16 + oi]);
	}
	return out;
}

// Ties high each of I0..I3 the table does not depend on (Vivado's DRC flags a connected pin its equation leaves out).
static void tie_unused(const Const &init, std::vector<SigBit> &pins)
{
	for (int k = 0; k < 4; k++) {
		if (!pins[k].wire)
			continue;
		bool used = false;
		for (int i = 0; i < 64 && !used; i++)
			if (!((i >> k) & 1))
				used = init[i] != init[i | (1 << k)];
		if (!used)
			pins[k] = State::S1;
	}
}

struct XilinxLutcyPass : public Pass {
	XilinxLutcyPass() : Pass("xilinx_lutcy", "Xilinx: absorb LUTs into Versal carry LUTs (LUT6CY)") { }
	void help() override
	{
		//   |---v---|---v---|---v---|---v---|---v---|---v---|---v---|---v---|---v---|---v---|
		log("\n");
		log("    xilinx_lutcy [selection]\n");
		log("\n");
		log("Absorbs a LUT (LUT1..LUT4, INV) into the Versal carry LUTs (LUT6CY) that read it,\n");
		log("as Vivado's opt_design does (its Retarget phase): when its output is read by\n");
		log("nothing but LUT6CY bit inputs (I0..I3; I4 is the carry-in), and each of those\n");
		log("LUT6CYs can take its inputs on the pins it frees and the ones tied off, the\n");
		log("LUT goes and the LUT6CYs' tables compute it. Repeats until nothing more fits\n");
		log("(a LUT's own inputs may then go the same way). LUTs and LUT6CYs with the keep\n");
		log("attribute, and LUTs driving a wire with it, are left alone. Operates on\n");
		log("post-techmap cells.\n");
		log("\n");
	}
	void execute(std::vector<std::string> args, RTLIL::Design *design) override
	{
		log_header(design, "Executing XILINX_LUTCY pass (absorb LUTs into LUT6CYs).\n");
		extra_args(args, 1, design);
		IdString lut6cy = design->twines().add("\\LUT6CY");

		for (auto module : design->selected_modules())
		{
			SigMap sigmap(module);
			int absorbed = 0, rounds = 0;
			while (true) {
				rounds++;
				// The LUTs by output, every bit's readers, and those that are LUT6CY bit inputs.
				dict<SigBit, Lut> lut_of;
				dict<SigBit, int> uses, cy_uses;
				dict<SigBit, pool<Cell *>> cy_readers;
				for (auto cell : module->cells()) {
					for (auto &conn : cell->connections())
						if (cell->input(conn.first))
							for (auto bit : sigmap(conn.second))
								if (bit.wire)
									uses[bit]++;
					if (cell->get_bool_attribute(ID::keep))
						continue;
					if (cell->type == lut6cy) {
						for (auto pin : cy_pins) {
							SigBit bit = sigmap(cell->getPort(pin));
							if (!bit.wire)
								continue;
							cy_uses[bit]++;
							cy_readers[bit].insert(cell);
						}
					} else if (cell->type == ID(INV)) {
						lut_of[sigmap(cell->getPort(ID::O))] = Lut{cell, Const(1, 2), {sigmap(cell->getPort(ID::I))}};
					} else if (cell->type.in(ID(LUT1), ID(LUT2), ID(LUT3), ID(LUT4))) {
						Lut l{cell, cell->getParam(ID::INIT), {}};
						for (int j = 0; j < cell->type.str()[4] - '0'; j++)
							l.ins.push_back(sigmap(cell->getPort(cy_pins[j])));
						lut_of[sigmap(cell->getPort(ID::O))] = l;
					}
				}
				// Output ports and kept wires read their bits too: the LUT driving one stays.
				for (auto wire : module->wires())
					if (wire->port_output || wire->get_bool_attribute(ID::keep))
						for (auto bit : sigmap(wire))
							if (bit.wire)
								uses[bit]++;

				int now = 0;
				pool<Cell *> touched;
				for (auto &it : lut_of) {
					SigBit n = it.first;
					const Lut &lut = it.second;
					if (!cy_uses.count(n) || uses.at(n) != cy_uses.at(n))
						continue;
					// Every reader must take it (the LUT goes) and be untouched this round (their pins are as indexed).
					bool ok = true;
					dict<Cell *, std::vector<SigBit>> new_pins;
					for (auto cy : cy_readers.at(n)) {
						std::vector<SigBit> old, pins;
						for (auto pin : cy_pins)
							old.push_back(sigmap(cy->getPort(pin)));
						if (touched.count(cy) || !absorbed_pins(old, n, lut, pins)) {
							ok = false;
							break;
						}
						new_pins[cy] = pins;
					}
					if (!ok)
						continue;
					for (auto &np : new_pins) {
						Cell *cy = np.first;
						std::vector<SigBit> old;
						for (auto pin : cy_pins)
							old.push_back(sigmap(cy->getPort(pin)));
						Const init = absorbed_init(cy->getParam(ID::INIT), old, n, lut, np.second);
						tie_unused(init, np.second);
						cy->setParam(ID::INIT, init);
						for (int k = 0; k < 4; k++)
							cy->setPort(cy_pins[k], np.second[k]);
						touched.insert(cy);
					}
					module->remove(lut.cell);
					now++;
				}
				absorbed += now;
				if (now == 0)
					break;
			}
			if (absorbed)
				log("Absorbed %d LUTs into LUT6CYs in %s (%d rounds).\n", absorbed, module, rounds);
		}
	}
} XilinxLutcyPass;

PRIVATE_NAMESPACE_END
