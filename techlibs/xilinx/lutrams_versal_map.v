// LUT RAMs for Versal. The definitions are in lutrams_versal.txt.
// A cell using no more than half of its read ports' bits becomes the
// half-SLICEM primitive (RAM32M16 -> RAM32M, RAM64M8 -> RAM64M), and one
// using a single bit (two for 32 words) a RAM64X1D (RAM32X1D per bit), or a
// RAM64X1S (RAM32X1S) when it reads where it writes, as Vivado trims them.


module $__XILINX_LUTRAM_SDP_ (...);

parameter INIT = 0;
parameter OPTION_ABITS = 5;
parameter WIDTH = 14;
parameter BITS_USED = 0;
parameter _TECHMAP_BITS_CONNMAP_ = 0;
parameter [OPTION_ABITS*_TECHMAP_BITS_CONNMAP_-1:0] _TECHMAP_CONNMAP_PORT_R_ADDR_ = 0;
parameter [OPTION_ABITS*_TECHMAP_BITS_CONNMAP_-1:0] _TECHMAP_CONNMAP_PORT_W_ADDR_ = 0;

input [WIDTH-1:0] PORT_W_WR_DATA;
input [OPTION_ABITS-1:0] PORT_W_ADDR;
input PORT_W_WR_EN;
input PORT_W_CLK;

output [WIDTH-1:0] PORT_R_RD_DATA;
input [OPTION_ABITS-1:0] PORT_R_ADDR;

function [(1 << OPTION_ABITS)-1:0] init_slice;
	input integer idx;
	integer i;
	for (i = 0; i < (1 << OPTION_ABITS); i = i + 1)
		init_slice[i] = INIT[i * WIDTH + idx];
endfunction

function [(2 << OPTION_ABITS)-1:0] init_slice2;
	input integer idx;
	integer i;
	for (i = 0; i < (1 << OPTION_ABITS); i = i + 1)
		init_slice2[2 * i +: 2] = INIT[i * WIDTH + idx * 2 +: 2];
endfunction

function integer popcount;
	input [WIDTH-1:0] v;
	integer i;
	begin
		popcount = 0;
		for (i = 0; i < WIDTH; i = i + 1)
			popcount = popcount + v[i];
	end
endfunction

// The lowest and highest bits used.
function integer lo_bit;
	input [WIDTH-1:0] v;
	integer i;
	begin
		lo_bit = 0;
		for (i = WIDTH - 1; i >= 0; i = i - 1)
			if (v[i])
				lo_bit = i;
	end
endfunction

function integer hi_bit;
	input [WIDTH-1:0] v;
	integer i;
	begin
		hi_bit = 0;
		for (i = 0; i < WIDTH; i = i + 1)
			if (v[i])
				hi_bit = i;
	end
endfunction

localparam USED = popcount(BITS_USED);
localparam LO = lo_bit(BITS_USED);
localparam HI = hi_bit(BITS_USED);
localparam SINGLE = USED == 1 && _TECHMAP_CONNMAP_PORT_R_ADDR_ == _TECHMAP_CONNMAP_PORT_W_ADDR_;

generate
case (OPTION_ABITS)
5: if (SINGLE)
	RAM32X1S
	#(
		.INIT(init_slice(LO)),
	)
	_TECHMAP_REPLACE_
	(
		.A0(PORT_W_ADDR[0]),
		.A1(PORT_W_ADDR[1]),
		.A2(PORT_W_ADDR[2]),
		.A3(PORT_W_ADDR[3]),
		.A4(PORT_W_ADDR[4]),
		.D(PORT_W_WR_DATA[LO]),
		.O(PORT_R_RD_DATA[LO]),
		.WE(PORT_W_WR_EN),
		.WCLK(PORT_W_CLK),
	);
else if (USED <= 2) begin
	RAM32X1D
	#(
		.INIT(init_slice(LO)),
	)
	_TECHMAP_REPLACE_
	(
		.A0(PORT_W_ADDR[0]),
		.A1(PORT_W_ADDR[1]),
		.A2(PORT_W_ADDR[2]),
		.A3(PORT_W_ADDR[3]),
		.A4(PORT_W_ADDR[4]),
		.D(PORT_W_WR_DATA[LO]),
		.WE(PORT_W_WR_EN),
		.WCLK(PORT_W_CLK),
		.DPRA0(PORT_R_ADDR[0]),
		.DPRA1(PORT_R_ADDR[1]),
		.DPRA2(PORT_R_ADDR[2]),
		.DPRA3(PORT_R_ADDR[3]),
		.DPRA4(PORT_R_ADDR[4]),
		.DPO(PORT_R_RD_DATA[LO]),
	);
	if (USED == 2)
		RAM32X1D
		#(
			.INIT(init_slice(HI)),
		)
		\_TECHMAP_REPLACE_.hi
		(
			.A0(PORT_W_ADDR[0]),
			.A1(PORT_W_ADDR[1]),
			.A2(PORT_W_ADDR[2]),
			.A3(PORT_W_ADDR[3]),
			.A4(PORT_W_ADDR[4]),
			.D(PORT_W_WR_DATA[HI]),
			.WE(PORT_W_WR_EN),
			.WCLK(PORT_W_CLK),
			.DPRA0(PORT_R_ADDR[0]),
			.DPRA1(PORT_R_ADDR[1]),
			.DPRA2(PORT_R_ADDR[2]),
			.DPRA3(PORT_R_ADDR[3]),
			.DPRA4(PORT_R_ADDR[4]),
			.DPO(PORT_R_RD_DATA[HI]),
		);
end else if (BITS_USED[13:6] == 0)
	RAM32M
	#(
		.INIT_C(init_slice2(0)),
		.INIT_B(init_slice2(1)),
		.INIT_A(init_slice2(2)),
	)
	_TECHMAP_REPLACE_
	(
		.DOA(PORT_R_RD_DATA[5:4]),
		.DOB(PORT_R_RD_DATA[3:2]),
		.DOC(PORT_R_RD_DATA[1:0]),
		.DIA(PORT_W_WR_DATA[5:4]),
		.DIB(PORT_W_WR_DATA[3:2]),
		.DIC(PORT_W_WR_DATA[1:0]),
		.ADDRA(PORT_R_ADDR),
		.ADDRB(PORT_R_ADDR),
		.ADDRC(PORT_R_ADDR),
		.ADDRD(PORT_W_ADDR),
		.WE(PORT_W_WR_EN),
		.WCLK(PORT_W_CLK),
	);
else
	RAM32M16
	#(
		.INIT_G(init_slice2(0)),
		.INIT_F(init_slice2(1)),
		.INIT_E(init_slice2(2)),
		.INIT_D(init_slice2(3)),
		.INIT_C(init_slice2(4)),
		.INIT_B(init_slice2(5)),
		.INIT_A(init_slice2(6)),
	)
	_TECHMAP_REPLACE_
	(
		.DOA(PORT_R_RD_DATA[13:12]),
		.DOB(PORT_R_RD_DATA[11:10]),
		.DOC(PORT_R_RD_DATA[9:8]),
		.DOD(PORT_R_RD_DATA[7:6]),
		.DOE(PORT_R_RD_DATA[5:4]),
		.DOF(PORT_R_RD_DATA[3:2]),
		.DOG(PORT_R_RD_DATA[1:0]),
		.DIA(PORT_W_WR_DATA[13:12]),
		.DIB(PORT_W_WR_DATA[11:10]),
		.DIC(PORT_W_WR_DATA[9:8]),
		.DID(PORT_W_WR_DATA[7:6]),
		.DIE(PORT_W_WR_DATA[5:4]),
		.DIF(PORT_W_WR_DATA[3:2]),
		.DIG(PORT_W_WR_DATA[1:0]),
		.ADDRA(PORT_R_ADDR),
		.ADDRB(PORT_R_ADDR),
		.ADDRC(PORT_R_ADDR),
		.ADDRD(PORT_R_ADDR),
		.ADDRE(PORT_R_ADDR),
		.ADDRF(PORT_R_ADDR),
		.ADDRG(PORT_R_ADDR),
		.ADDRH(PORT_W_ADDR),
		.WE(PORT_W_WR_EN),
		.WCLK(PORT_W_CLK),
	);
6: if (SINGLE)
	RAM64X1S
	#(
		.INIT(init_slice(LO)),
	)
	_TECHMAP_REPLACE_
	(
		.A0(PORT_W_ADDR[0]),
		.A1(PORT_W_ADDR[1]),
		.A2(PORT_W_ADDR[2]),
		.A3(PORT_W_ADDR[3]),
		.A4(PORT_W_ADDR[4]),
		.A5(PORT_W_ADDR[5]),
		.D(PORT_W_WR_DATA[LO]),
		.O(PORT_R_RD_DATA[LO]),
		.WE(PORT_W_WR_EN),
		.WCLK(PORT_W_CLK),
	);
else if (USED == 1)
	RAM64X1D
	#(
		.INIT(init_slice(LO)),
	)
	_TECHMAP_REPLACE_
	(
		.A0(PORT_W_ADDR[0]),
		.A1(PORT_W_ADDR[1]),
		.A2(PORT_W_ADDR[2]),
		.A3(PORT_W_ADDR[3]),
		.A4(PORT_W_ADDR[4]),
		.A5(PORT_W_ADDR[5]),
		.D(PORT_W_WR_DATA[LO]),
		.WE(PORT_W_WR_EN),
		.WCLK(PORT_W_CLK),
		.DPRA0(PORT_R_ADDR[0]),
		.DPRA1(PORT_R_ADDR[1]),
		.DPRA2(PORT_R_ADDR[2]),
		.DPRA3(PORT_R_ADDR[3]),
		.DPRA4(PORT_R_ADDR[4]),
		.DPRA5(PORT_R_ADDR[5]),
		.DPO(PORT_R_RD_DATA[LO]),
	);
else if (BITS_USED[6:3] == 0)
	RAM64M
	#(
		.INIT_C(init_slice(0)),
		.INIT_B(init_slice(1)),
		.INIT_A(init_slice(2)),
	)
	_TECHMAP_REPLACE_
	(
		.DOA(PORT_R_RD_DATA[2]),
		.DOB(PORT_R_RD_DATA[1]),
		.DOC(PORT_R_RD_DATA[0]),
		.DIA(PORT_W_WR_DATA[2]),
		.DIB(PORT_W_WR_DATA[1]),
		.DIC(PORT_W_WR_DATA[0]),
		.ADDRA(PORT_R_ADDR),
		.ADDRB(PORT_R_ADDR),
		.ADDRC(PORT_R_ADDR),
		.ADDRD(PORT_W_ADDR),
		.WE(PORT_W_WR_EN),
		.WCLK(PORT_W_CLK),
	);
else
	RAM64M8
	#(
		.INIT_G(init_slice(0)),
		.INIT_F(init_slice(1)),
		.INIT_E(init_slice(2)),
		.INIT_D(init_slice(3)),
		.INIT_C(init_slice(4)),
		.INIT_B(init_slice(5)),
		.INIT_A(init_slice(6)),
	)
	_TECHMAP_REPLACE_
	(
		.DOA(PORT_R_RD_DATA[6]),
		.DOB(PORT_R_RD_DATA[5]),
		.DOC(PORT_R_RD_DATA[4]),
		.DOD(PORT_R_RD_DATA[3]),
		.DOE(PORT_R_RD_DATA[2]),
		.DOF(PORT_R_RD_DATA[1]),
		.DOG(PORT_R_RD_DATA[0]),
		.DIA(PORT_W_WR_DATA[6]),
		.DIB(PORT_W_WR_DATA[5]),
		.DIC(PORT_W_WR_DATA[4]),
		.DID(PORT_W_WR_DATA[3]),
		.DIE(PORT_W_WR_DATA[2]),
		.DIF(PORT_W_WR_DATA[1]),
		.DIG(PORT_W_WR_DATA[0]),
		.ADDRA(PORT_R_ADDR),
		.ADDRB(PORT_R_ADDR),
		.ADDRC(PORT_R_ADDR),
		.ADDRD(PORT_R_ADDR),
		.ADDRE(PORT_R_ADDR),
		.ADDRF(PORT_R_ADDR),
		.ADDRG(PORT_R_ADDR),
		.ADDRH(PORT_W_ADDR),
		.WE(PORT_W_WR_EN),
		.WCLK(PORT_W_CLK),
	);
default:
	$error("invalid OPTION_ABITS/WIDTH combination");
endcase
endgenerate

endmodule
