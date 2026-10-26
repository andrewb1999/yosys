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

USING_YOSYS_NAMESPACE
PRIVATE_NAMESPACE_BEGIN

struct XilinxCfgRegsPass : public Pass {
	XilinxCfgRegsPass() : Pass("xilinx_cfg_regs", "keep registers that only ever hold their value, as Vivado does") { }
	void help() override
	{
		//   |---v---|---v---|---v---|---v---|---v---|---v---|---v---|---v---|---v---|---v---|
		log("\n");
		log("    xilinx_cfg_regs [selection]\n");
		log("\n");
		log("A register whose D is its own Q (x <= x, no enable or reset) never changes after\n");
		log("configuration: its value is its INIT, which a tool may set per instance after\n");
		log("synthesis (one synthesized tile, configured differently where it is placed).\n");
		log("Vivado keeps such a register; opt_dff would take it for a constant (its initial\n");
		log("value, x when it has none) and remove it with the logic it selects. This pass,\n");
		log("run after proc, sets keep on them, which opt_dff leaves alone.\n");
		log("\n");
	}
	void execute(std::vector<std::string> args, RTLIL::Design *design) override
	{
		log_header(design, "Executing XILINX_CFG_REGS pass (keep registers that only hold their value).\n");
		extra_args(args, 1, design);

		for (auto module : design->selected_modules()) {
			SigMap sigmap(module);
			int n = 0;
			for (auto cell : module->selected_cells()) {
				if (!cell->is_builtin_ff())
					continue;
				FfData ff(nullptr, cell);
				if (!ff.has_clk || ff.has_ce || ff.has_srst || ff.has_arst || ff.has_sr || ff.has_aload)
					continue;
				if (sigmap(ff.sig_d) != sigmap(ff.sig_q))
					continue;
				cell->set_bool_attribute(ID::keep);
				log("Keeping configuration register %s (%d bits) in %s.\n", log_signal(ff.sig_q), ff.width, module);
				n++;
			}
			if (n)
				log("Kept %d configuration registers in %s.\n", n, module);
		}
	}
} XilinxCfgRegsPass;

PRIVATE_NAMESPACE_END
