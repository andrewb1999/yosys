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
#include "kernel/celltypes.h"
#include "kernel/mem.h"
#include "kernel/newcelltypes.h"

USING_YOSYS_NAMESPACE
PRIVATE_NAMESPACE_BEGIN

// Cells whose output bits depend on fewer than all of their input bits (deps); any other depends on all of them.
static bool bitwise(IdString type)
{
	return type.in(ID($not), ID($pos), ID($buf), ID($and), ID($or), ID($xor), ID($xnor), ID($add), ID($sub),
		       ID($mul), ID($neg), ID($alu), ID($shl), ID($sshl), ID($mux), ID($bwmux), ID($pmux), ID($bmux),
		       ID($demux)) ||
	       StaticCellTypes::categories.is_ff(type);
}

struct DeadBitsWorker {
	Module *module;
	SigMap sigmap;
	std::vector<Mem> mems;
	// The cell output bits driving a signal bit (cell, index; several on a net with more than one driver, e.g.
	// tristate buffers), and the memory read port bits (memory, port, index).
	dict<SigBit, std::vector<std::pair<Cell *, int>>> driver;
	dict<SigBit, std::vector<std::tuple<int, int, int>>> mem_driver;
	pool<SigBit> live;
	std::vector<SigBit> queue;
	// Cells depending on all of their inputs whose inputs are marked; per memory, its live columns and read ports.
	pool<Cell *> expanded;
	std::vector<pool<int>> live_cols, live_rd;
	int cut_bits = 0, cut_cells = 0, cut_cols = 0;

	DeadBitsWorker(Module *module) : module(module), sigmap(module), mems(Mem::get_all_memories(module)) {}

	static bool internal(Cell *cell) {
		return cell->type.begins_with("$") && yosys_celltypes.cell_known(cell->type);
	}

	void mark(SigBit bit) {
		bit = sigmap(bit);
		if (bit.wire && live.insert(bit).second)
			queue.push_back(bit);
	}

	void mark(const SigSpec &sig) {
		for (auto bit : sig)
			mark(bit);
	}

	// Calls f(port, index) on each input bit that output bit idx (of any output port) depends on: a bitwise one's bit idx (a
	// narrower input's top bit, its extension), a sum's, difference's or product's bits 0..idx (the result modulo
	// 2^(idx+1)), a flop's data bit idx and all of its controls, a mux's data bits at idx and all of its select.
	template <typename F> static void deps(Cell *cell, int idx, F f) {
		auto all = [&](IdString p) {
			for (int i = 0; i < GetSize(cell->getPort(p)); i++)
				f(p, i);
		};
		auto upto = [&](IdString p) {
			for (int i = 0; i < std::min(idx + 1, GetSize(cell->getPort(p))); i++)
				f(p, i);
		};
		auto at = [&](IdString p) {
			if (GetSize(cell->getPort(p)))
				f(p, std::min(idx, GetSize(cell->getPort(p)) - 1));
		};
		IdString t = cell->type;
		if (t.in(ID($not), ID($pos), ID($buf))) {
			at(ID::A);
		} else if (t.in(ID($and), ID($or), ID($xor), ID($xnor))) {
			at(ID::A);
			at(ID::B);
		} else if (t.in(ID($add), ID($sub), ID($mul), ID($neg))) {
			upto(ID::A);
			if (cell->hasPort(ID::B))
				upto(ID::B);
		} else if (t == ID($alu)) {
			upto(ID::A);
			upto(ID::B);
			all(ID::CI);
			all(ID::BI);
		} else if (t.in(ID($shl), ID($sshl))) {
			upto(ID::A);
			all(ID::B);
		} else if (t.in(ID($mux), ID($bwmux))) {
			f(ID::A, idx);
			f(ID::B, idx);
			if (t == ID($bwmux))
				f(ID::S, idx);
			else
				all(ID::S);
		} else if (t == ID($pmux)) {
			int w = GetSize(cell->getPort(ID::Y));
			f(ID::A, idx);
			for (int i = idx; i < GetSize(cell->getPort(ID::B)); i += w)
				f(ID::B, i);
			all(ID::S);
		} else if (t == ID($bmux)) {
			int w = GetSize(cell->getPort(ID::Y));
			for (int i = idx; i < GetSize(cell->getPort(ID::A)); i += w)
				f(ID::A, i);
			all(ID::S);
		} else if (t == ID($demux)) {
			f(ID::A, idx % GetSize(cell->getPort(ID::A)));
			all(ID::S);
		} else {
			int w = StaticCellTypes::categories.is_ff(t) ? GetSize(cell->getPort(ID::Q)) : -1;
			for (auto &conn : cell->connections())
				if (cell->input(conn.first)) {
					if (conn.first.in(ID::D, ID::AD, ID::SET, ID::CLR) && GetSize(conn.second) == w)
						f(conn.first, idx);
					else
						all(conn.first);
				}
		}
	}

	// A memory's read port bit: the port's address and controls, its column's writes (data, enable, address, clock).
	void mem_bit(int m, int p, int idx) {
		Mem &mem = mems[m];
		MemRd &rd = mem.rd_ports[p];
		if (live_rd[m].insert(p).second) {
			mark(rd.clk);
			mark(rd.en);
			mark(rd.arst);
			mark(rd.srst);
			mark(rd.addr);
		}
		int col = idx % mem.width;
		if (!live_cols[m].insert(col).second)
			return;
		for (auto &wr : mem.wr_ports) {
			mark(wr.clk);
			mark(wr.addr);
			for (int sub = 0; sub < (1 << wr.wide_log2); sub++) {
				mark(wr.data[sub * mem.width + col]);
				mark(wr.en[sub * mem.width + col]);
			}
		}
	}

	void run() {
		live_cols.resize(GetSize(mems));
		live_rd.resize(GetSize(mems));
		for (int m = 0; m < GetSize(mems); m++)
			for (int p = 0; p < GetSize(mems[m].rd_ports); p++) {
				SigSpec data = sigmap(mems[m].rd_ports[p].data);
				for (int i = 0; i < GetSize(data); i++)
					if (data[i].wire)
						mem_driver[data[i]].push_back({m, p, i});
			}

		// Roots: output ports, kept wires, cells of no known type (all of their pins), kept cells and ones without
		// outputs (all of their inputs), kept memories (all of their read ports).
		for (auto wire : module->wires())
			if (wire->port_output || wire->get_bool_attribute(ID::keep))
				mark(SigSpec(wire));
		for (auto cell : module->cells()) {
			if (cell->is_mem_cell())
				continue;
			if (!internal(cell)) {
				for (auto &conn : cell->connections())
					mark(conn.second);
				continue;
			}
			bool outputs = false;
			for (auto &conn : cell->connections())
				if (cell->output(conn.first)) {
					outputs = true;
					SigSpec sig = sigmap(conn.second);
					for (int i = 0; i < GetSize(sig); i++)
						if (sig[i].wire)
							driver[sig[i]].push_back({cell, i});
				}
			if (!outputs || cell->has_keep_attr())
				for (auto &conn : cell->connections())
					if (cell->input(conn.first))
						mark(conn.second);
		}
		for (int m = 0; m < GetSize(mems); m++)
			if (mems[m].get_bool_attribute(ID::keep))
				for (int p = 0; p < GetSize(mems[m].rd_ports); p++)
					for (int i = 0; i < GetSize(mems[m].rd_ports[p].data); i++)
						mem_bit(m, p, i);

		while (!queue.empty()) {
			SigBit bit = queue.back();
			queue.pop_back();
			auto it = driver.find(bit);
			if (it != driver.end())
				for (auto [cell, idx] : it->second)
					if (bitwise(cell->type) || expanded.insert(cell).second)
						deps(cell, idx, [&](IdString p, int i) { mark(cell->getPort(p)[i]); });
			auto mt = mem_driver.find(bit);
			if (mt != mem_driver.end())
				for (auto [m, p, idx] : mt->second)
					mem_bit(m, p, idx);
		}
	}

	// Ties each input bit no live output of its cell depends on to 0, and a dead memory column's write data to x
	// (opt_mem then drops the column). Cells with no live output are left to opt_clean.
	void cut() {
		for (auto cell : module->cells()) {
			if (cell->is_mem_cell() || !internal(cell) || cell->has_keep_attr() || !bitwise(cell->type))
				continue;
			pool<std::pair<IdString, int>> need;
			for (auto &conn : cell->connections())
				if (cell->output(conn.first))
					for (int i = 0; i < GetSize(conn.second); i++)
						if (live.count(sigmap(conn.second[i])))
							deps(cell, i, [&](IdString p, int k) { need.insert({p, k}); });
			if (need.empty())
				continue;
			bool changed = false;
			for (auto &conn : cell->connections()) {
				if (!cell->input(conn.first))
					continue;
				SigSpec sig = conn.second;
				bool port_changed = false;
				for (int i = 0; i < GetSize(sig); i++)
					if (sig[i].wire && !need.count({conn.first, i})) {
						sig[i] = State::S0;
						port_changed = true;
						cut_bits++;
					}
				if (port_changed) {
					log_debug("  %s %s port %s: %s -> %s\n", cell->type, cell->name,
						  module->twines().str(conn.first).c_str(), log_signal(conn.second), log_signal(sig));
					cell->setPort(conn.first, sig);
					changed = true;
				}
			}
			cut_cells += changed;
		}

		for (int m = 0; m < GetSize(mems); m++) {
			Mem &mem = mems[m];
			if (live_cols[m].empty())
				continue;
			int dead = 0;
			for (int col = 0; col < mem.width; col++) {
				if (live_cols[m].count(col))
					continue;
				dead++;
				for (auto &wr : mem.wr_ports)
					for (int sub = 0; sub < (1 << wr.wide_log2); sub++)
						wr.data[sub * mem.width + col] = State::Sx;
			}
			if (!dead)
				continue;
			log("  memory %s: %d of %d columns dead\n", mem.memid.unescape(), dead, mem.width);
			cut_cols += dead;
			mem.emit();
		}
	}
};

struct OptDeadbitsPass : public Pass {
	OptDeadbitsPass() : Pass("opt_deadbits", "remove logic that only feeds dead bits") { }
	void help() override
	{
		//   |---v---|---v---|---v---|---v---|---v---|---v---|---v---|---v---|---v---|---v---|
		log("\n");
		log("    opt_deadbits [selection]\n");
		log("\n");
		log("Finds the signal bits that can reach an output port, a kept wire or cell, or a\n");
		log("cell of no known type, bit by bit through the cells: a sum's, difference's or\n");
		log("product's result bit depends on its operands' bits up to its own, a bitwise\n");
		log("cell's, mux's or flop's on the same bit and the controls, a memory read's on\n");
		log("its column's writes. Every other bit is dead, also where it sits in a word\n");
		log("that is partly live or feeds only itself (a loop-carried register whose low\n");
		log("bits only are read, which opt_clean keeps whole). Inputs that feed only dead\n");
		log("bits are tied to 0 and a memory's dead columns' write data to x, so that\n");
		log("wreduce narrows the cells and opt_mem the memories, and opt_clean removes\n");
		log("what is left unread.\n");
		log("\n");
	}
	void execute(std::vector<std::string> args, RTLIL::Design *design) override
	{
		log_header(design, "Executing OPT_DEADBITS pass (remove logic that only feeds dead bits).\n");
		extra_args(args, 1, design);

		for (auto module : design->selected_whole_modules_warn()) {
			if (module->has_processes_warn())
				continue;
			DeadBitsWorker worker(module);
			worker.run();
			worker.cut();
			if (worker.cut_bits || worker.cut_cols)
				log("Tied %d input bits of %d cells and %d memory columns in %s.\n", worker.cut_bits,
				    worker.cut_cells, worker.cut_cols, module);
		}
	}
} OptDeadbitsPass;

PRIVATE_NAMESPACE_END
