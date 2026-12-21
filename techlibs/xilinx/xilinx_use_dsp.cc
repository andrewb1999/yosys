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

// Vivado's USE_DSP on a module or wire (either case, as is its value):
// 1 for "yes" (or "true"), 0 for "no" (or "false"), -1 without either
static int use_dsp_value(const RTLIL::AttrObject *obj, RTLIL::IdString upper)
{
	for (auto id : {ID(use_dsp), upper}) {
		std::string v = obj->get_string_attribute(id);
		std::transform(v.begin(), v.end(), v.begin(), ::tolower);
		if (v == "yes" || v == "true")
			return 1;
		if (v == "no" || v == "false")
			return 0;
	}
	return -1;
}

struct UseDspWorker
{
	Module *module;
	SigMap sigmap;
	RTLIL::IdString upper;
	pool<SigBit> covered[2]; // bits a wire's "no" (0) or "yes" (1) covers

	UseDspWorker(Module *module, RTLIL::IdString upper) : module(module), sigmap(module), upper(upper) {}

	void index()
	{
		for (auto wire : module->wires()) {
			int value = use_dsp_value(wire, upper);
			if (value >= 0)
				for (auto bit : sigmap(wire))
					if (bit.wire)
						covered[value].insert(bit);
		}
		if (covered[0].empty() && covered[1].empty())
			return;

		// A register's covers what it loads, through muxes and further
		// registers too
		dict<SigBit, std::vector<SigBit>> sources;
		for (auto cell : module->cells()) {
			if (cell->type.in(ID($dff), ID($dffe), ID($sdff), ID($sdffe), ID($sdffce), ID($adff), ID($adffe))) {
				SigSpec d = sigmap(cell->getPort(ID::D)), q = sigmap(cell->getPort(ID::Q));
				for (int i = 0; i < GetSize(q); i++)
					sources[q[i]].push_back(d[i]);
			} else if (cell->type.in(ID($mux), ID($pmux))) {
				SigSpec a = sigmap(cell->getPort(ID::A)), b = sigmap(cell->getPort(ID::B)), y = sigmap(cell->getPort(ID::Y));
				for (int i = 0; i < GetSize(y); i++) {
					sources[y[i]].push_back(a[i]);
					for (int j = i; j < GetSize(b); j += GetSize(y))
						sources[y[i]].push_back(b[j]);
				}
			}
		}
		for (auto &bits : covered) {
			std::vector<SigBit> queue(bits.begin(), bits.end());
			while (!queue.empty()) {
				auto it = sources.find(queue.back());
				queue.pop_back();
				if (it == sources.end())
					continue;
				for (auto bit : it->second)
					if (bit.wire && bits.insert(bit).second)
						queue.push_back(bit);
			}
		}
	}

	bool drives(Cell *cell, const pool<SigBit> &bits)
	{
		if (!bits.empty())
			for (auto bit : sigmap(cell->getPort(ID::Y)))
				if (bits.count(bit))
					return true;
		return false;
	}

	void run()
	{
		int of_module = use_dsp_value(module, upper);
		index();

		int count[2] = {0, 0};
		for (auto cell : module->selected_cells()) {
			if (!cell->type.in(ID($mul), ID($add), ID($sub), ID($neg), ID($macc), ID($macc_v2), ID($alu)))
				continue;
			int value = drives(cell, covered[0]) ? 0 : drives(cell, covered[1]) ? 1 : of_module;
			if (value < 0)
				continue;
			cell->set_string_attribute(ID(use_dsp), value ? "yes" : "no");
			count[value]++;
		}
		if (count[0] || count[1])
			log("Marked %d arithmetic cells for DSPs and %d for the fabric in %s.\n", count[1], count[0], module);
	}
};

struct XilinxUseDspPass : public Pass {
	XilinxUseDspPass() : Pass("xilinx_use_dsp", "carry USE_DSP from modules and wires to their arithmetic cells") { }
	void help() override
	{
		//   |---v---|---v---|---v---|---v---|---v---|---v---|---v---|---v---|---v---|---v---|
		log("\n");
		log("    xilinx_use_dsp [selection]\n");
		log("\n");
		log("Vivado's USE_DSP = \"yes\" on a module, or on a wire, puts that module's arithmetic\n");
		log("(or the arithmetic driving the wire) in DSPs, a multiplier whatever its width;\n");
		log("\"no\" keeps it out of them. A register's goes for the arithmetic it loads, through\n");
		log("muxes and further registers too. A wire's comes before its module's, and \"no\"\n");
		log("before \"yes\" where two wires disagree. A module's does not go for the modules in\n");
		log("it.\n");
		log("\n");
		log("Flattening loses a module's attributes, so this pass, run before flatten, sets\n");
		log("use_dsp to \"yes\" or \"no\" on the $mul, $add, $sub, $neg, $macc and $alu cells\n");
		log("these attributes (use_dsp or USE_DSP; \"yes\" or \"true\", \"no\" or \"false\", in any\n");
		log("case) cover. synth_xilinx -family versal then maps the \"yes\" multipliers to\n");
		log("DSP58s below its minimum widths, where xilinx_dsp packs their registers and\n");
		log("post-adder as for any other, and the \"no\" ones to the fabric.\n");
		log("\n");
	}
	void execute(std::vector<std::string> args, RTLIL::Design *design) override
	{
		log_header(design, "Executing XILINX_USE_DSP pass (USE_DSP onto arithmetic cells).\n");
		extra_args(args, 1, design);

		RTLIL::IdString upper = design->twines().add("\\USE_DSP");
		for (auto module : design->selected_modules())
			UseDspWorker(module, upper).run();
	}
} XilinxUseDspPass;

PRIVATE_NAMESPACE_END
