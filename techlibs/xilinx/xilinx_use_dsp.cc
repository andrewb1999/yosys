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

// Vivado's USE_DSP = "yes" (any case; also "true"), on a module or a wire.
static bool use_dsp_yes(const RTLIL::AttrObject *obj, RTLIL::IdString upper)
{
	for (auto id : {ID(use_dsp), upper}) {
		std::string v = obj->get_string_attribute(id);
		std::transform(v.begin(), v.end(), v.begin(), ::tolower);
		if (v == "yes" || v == "true")
			return true;
	}
	return false;
}

struct XilinxUseDspPass : public Pass {
	XilinxUseDspPass() : Pass("xilinx_use_dsp", "carry USE_DSP from modules and wires to their arithmetic cells") { }
	void help() override
	{
		//   |---v---|---v---|---v---|---v---|---v---|---v---|---v---|---v---|---v---|---v---|
		log("\n");
		log("    xilinx_use_dsp [selection]\n");
		log("\n");
		log("Vivado's USE_DSP = \"yes\" on a module, or on a wire, puts that module's arithmetic\n");
		log("(or the arithmetic driving the wire) in DSPs, a multiplier whatever its width.\n");
		log("Flattening loses a module's attributes, so this pass, run before flatten, sets\n");
		log("use_dsp = \"yes\" on the $mul, $add, $sub, $neg, $macc and $alu cells of every\n");
		log("module with use_dsp (or USE_DSP) \"yes\" or \"true\" (any case), and on those cells\n");
		log("of any module that drive a wire with it. synth_xilinx -family versal then maps\n");
		log("those multipliers to DSP58s below its minimum widths, where xilinx_dsp packs\n");
		log("their registers and post-adder as for any other.\n");
		log("\n");
	}
	void execute(std::vector<std::string> args, RTLIL::Design *design) override
	{
		log_header(design, "Executing XILINX_USE_DSP pass (USE_DSP onto arithmetic cells).\n");
		extra_args(args, 1, design);

		RTLIL::IdString upper = design->twines().add("\\USE_DSP");
		for (auto module : design->selected_modules()) {
			bool all = use_dsp_yes(module, upper);
			SigMap sigmap(module);
			pool<SigBit> marked;
			if (!all)
				for (auto wire : module->wires())
					if (use_dsp_yes(wire, upper))
						for (auto bit : sigmap(wire))
							marked.insert(bit);
			if (!all && marked.empty())
				continue;
			int n = 0;
			for (auto cell : module->selected_cells()) {
				if (!cell->type.in(ID($mul), ID($add), ID($sub), ID($neg), ID($macc), ID($macc_v2), ID($alu)))
					continue;
				bool drives = false;
				if (!all)
					for (auto bit : sigmap(cell->getPort(ID::Y)))
						drives |= marked.count(bit) > 0;
				if (all || drives) {
					cell->set_string_attribute(ID(use_dsp), "yes");
					n++;
				}
			}
			if (n)
				log("Marked %d arithmetic cells use_dsp in %s.\n", n, module);
		}
	}
} XilinxUseDspPass;

PRIVATE_NAMESPACE_END
