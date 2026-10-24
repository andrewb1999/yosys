// Versal block RAMs (RAMB18E5, RAMB36E5) for the rules of brams_versal.txt: brams_xcu_map.v with the
// Versal primitives' ports (addresses in 9-bit units, as the rules give them; asynchronous resets, no address enables) and
// without INIT_A/INIT_B, which they do not have.

module $__XILINX_BLOCKRAM_TDP_ (...);

parameter INIT = 0;
parameter OPTION_MODE = "FULL";
parameter OPTION_HAS_RDFIRST = 0;

parameter PORT_A_RD_WIDTH = 1;
parameter PORT_A_WR_WIDTH = 1;
parameter PORT_A_WR_EN_WIDTH = 1;
parameter PORT_A_RD_USED = 1;
parameter PORT_A_WR_USED = 1;
parameter PORT_A_OPTION_WRITE_MODE = "NO_CHANGE";
parameter PORT_A_RD_INIT_VALUE = 0;
parameter PORT_A_RD_SRST_VALUE = 1;

parameter PORT_B_RD_WIDTH = 1;
parameter PORT_B_WR_WIDTH = 1;
parameter PORT_B_WR_EN_WIDTH = 1;
parameter PORT_B_RD_USED = 0;
parameter PORT_B_WR_USED = 0;
parameter PORT_B_OPTION_WRITE_MODE = "NO_CHANGE";
parameter PORT_B_RD_INIT_VALUE = 0;
parameter PORT_B_RD_SRST_VALUE = 0;

input PORT_A_CLK;
input PORT_A_CLK_EN;
input [15:0] PORT_A_ADDR;
input [PORT_A_WR_WIDTH-1:0] PORT_A_WR_DATA;
input [PORT_A_WR_EN_WIDTH-1:0] PORT_A_WR_EN;
output [PORT_A_RD_WIDTH-1:0] PORT_A_RD_DATA;
input PORT_A_RD_SRST;

input PORT_B_CLK;
input PORT_B_CLK_EN;
input [15:0] PORT_B_ADDR;
input [PORT_B_WR_WIDTH-1:0] PORT_B_WR_DATA;
input [PORT_B_WR_EN_WIDTH-1:0] PORT_B_WR_EN;
output [PORT_B_RD_WIDTH-1:0] PORT_B_RD_DATA;
input PORT_B_RD_SRST;

`include "brams_defs.vh"

`define PARAMS_COMMON \
	.WRITE_MODE_A(PORT_A_OPTION_WRITE_MODE), \
	.WRITE_MODE_B(PORT_B_OPTION_WRITE_MODE), \
	.READ_WIDTH_A(PORT_A_RD_USED ? PORT_A_RD_WIDTH : 0), \
	.READ_WIDTH_B(PORT_B_RD_USED ? PORT_B_RD_WIDTH : 0), \
	.WRITE_WIDTH_A(PORT_A_WR_USED ? PORT_A_WR_WIDTH : 0), \
	.WRITE_WIDTH_B(PORT_B_WR_USED ? PORT_B_WR_WIDTH : 0), \
	.DOA_REG(0), \
	.DOB_REG(0), \
	.SRVAL_A(ival(PORT_A_RD_WIDTH, PORT_A_RD_INIT_VALUE)), \
	.SRVAL_B(ival(PORT_B_RD_WIDTH, PORT_B_RD_INIT_VALUE)),

`define PORTS_COMMON \
	.DOUTADOUT(DO_A), \
	.DOUTPADOUTP(DOP_A), \
	.DINADIN(DI_A), \
	.DINPADINP(DIP_A), \
	.DOUTBDOUT(DO_B), \
	.DOUTPBDOUTP(DOP_B), \
	.DINBDIN(DI_B), \
	.DINPBDINP(DIP_B), \
	.CLKARDCLK(PORT_A_CLK), \
	.CLKBWRCLK(PORT_B_CLK), \
	.ENARDEN(PORT_A_CLK_EN), \
	.ENBWREN(PORT_B_CLK_EN), \
	.REGCEAREGCE(1'b0), \
	.REGCEB(1'b0), \
	.ARST_A(1'b0), \
	.ARST_B(1'b0), \
	.RSTRAMARSTRAM(PORT_A_RD_SRST), \
	.RSTRAMB(PORT_B_RD_SRST), \
	.RSTREGARSTREG(1'b0), \
	.RSTREGB(1'b0), \
	.WEA(WE_A), \
	.WEBWE(WE_B), \
	.SLEEP(1'b0),

`MAKE_DI(DI_A, DIP_A, PORT_A_WR_DATA)
`MAKE_DI(DI_B, DIP_B, PORT_B_WR_DATA)
`MAKE_DO(DO_A, DOP_A, PORT_A_RD_DATA)
`MAKE_DO(DO_B, DOP_B, PORT_B_RD_DATA)

wire [3:0] WE_A = {4{PORT_A_WR_EN}};
wire [3:0] WE_B = {4{PORT_B_WR_EN}};

generate

if (OPTION_MODE == "HALF") begin
	RAMB18E5 #(
		`PARAMS_INIT_18
		`PARAMS_INITP_18
		`PARAMS_COMMON
	) _TECHMAP_REPLACE_ (
		`PORTS_COMMON
		.ADDRARDADDR(PORT_A_ADDR[10:0]),
		.ADDRBWRADDR(PORT_B_ADDR[10:0]),
	);
end else if (OPTION_MODE == "FULL") begin
	RAMB36E5 #(
		`PARAMS_INIT_36
		`PARAMS_INITP_36
		`PARAMS_COMMON
	) _TECHMAP_REPLACE_ (
		`PORTS_COMMON
		.ADDRARDADDR(PORT_A_ADDR[11:0]),
		.ADDRBWRADDR(PORT_B_ADDR[11:0]),
	);
end

endgenerate

endmodule


// Cascades: OPTION_CASC "C2" or "C4", that many RAMB36E5s one above the other (CASCADE_ORDER FIRST to
// LAST), each a bank of the addresses (the bits above the block's 12) at the TDP widths. A port's read
// data goes up the chain, CASDOUT into the next block's CASDIN, and leaves the top one: each block's
// CASDOMUX takes the cascade input when the bank read is below it, registered in the block with its read
// data latch (CASDOMUXEN, the port's enable). Each block's write enable is gated by its bank; in
// NO_CHANGE mode a write moves neither the selects nor the other banks' latches, so the read data stays.

module $__XILINX_BLOCKRAM_CASC_ (...);

parameter INIT = 0;
parameter OPTION_CASC = "C2";

parameter PORT_A_RD_WIDTH = 1;
parameter PORT_A_WR_WIDTH = 1;
parameter PORT_A_WR_EN_WIDTH = 1;
parameter PORT_A_RD_USED = 1;
parameter PORT_A_WR_USED = 1;
parameter PORT_A_OPTION_WRITE_MODE = "NO_CHANGE";
parameter PORT_A_RD_INIT_VALUE = 0;
parameter PORT_A_RD_SRST_VALUE = 1;

parameter PORT_B_RD_WIDTH = 1;
parameter PORT_B_WR_WIDTH = 1;
parameter PORT_B_WR_EN_WIDTH = 1;
parameter PORT_B_RD_USED = 0;
parameter PORT_B_WR_USED = 0;
parameter PORT_B_OPTION_WRITE_MODE = "NO_CHANGE";
parameter PORT_B_RD_INIT_VALUE = 0;
parameter PORT_B_RD_SRST_VALUE = 0;

input PORT_A_CLK;
input PORT_A_CLK_EN;
input [15:0] PORT_A_ADDR;
input [PORT_A_WR_WIDTH-1:0] PORT_A_WR_DATA;
input [PORT_A_WR_EN_WIDTH-1:0] PORT_A_WR_EN;
output [PORT_A_RD_WIDTH-1:0] PORT_A_RD_DATA;
input PORT_A_RD_SRST;

input PORT_B_CLK;
input PORT_B_CLK_EN;
input [15:0] PORT_B_ADDR;
input [PORT_B_WR_WIDTH-1:0] PORT_B_WR_DATA;
input [PORT_B_WR_EN_WIDTH-1:0] PORT_B_WR_EN;
output [PORT_B_RD_WIDTH-1:0] PORT_B_RD_DATA;
input PORT_B_RD_SRST;

localparam H = OPTION_CASC == "C4" ? 4 : 2;
localparam BB = OPTION_CASC == "C4" ? 2 : 1;

wire [BB-1:0] BANK_A = PORT_A_ADDR[12 +: BB];
wire [BB-1:0] BANK_B = PORT_B_ADDR[12 +: BB];
wire HOLD_A = PORT_A_OPTION_WRITE_MODE == "NO_CHANGE" && |PORT_A_WR_EN;
wire HOLD_B = PORT_B_OPTION_WRITE_MODE == "NO_CHANGE" && |PORT_B_WR_EN;

wire [32*H-1:0] CDA, CDB;
wire [4*H-1:0] CDPA, CDPB;
wire [PORT_A_RD_WIDTH*H-1:0] RDA;
wire [PORT_B_RD_WIDTH*H-1:0] RDB;
assign PORT_A_RD_DATA = RDA[PORT_A_RD_WIDTH*(H-1) +: PORT_A_RD_WIDTH];
assign PORT_B_RD_DATA = RDB[PORT_B_RD_WIDTH*(H-1) +: PORT_B_RD_WIDTH];

genvar j;
generate
for (j = 0; j < H; j = j + 1) begin: blk
	localparam P = j == 0 ? 0 : j - 1;
	wire SEL_A = BANK_A == j;
	wire SEL_B = BANK_B == j;
	$__XILINX_BLOCKRAM_CASC_MEMBER_ #(
		.INIT(INIT[j*36864 +: 36864]),
		.ORDER_A(!PORT_A_RD_USED ? "NONE" : j == 0 ? "FIRST" : j == H - 1 ? "LAST" : "MIDDLE"),
		.ORDER_B(!PORT_B_RD_USED ? "NONE" : j == 0 ? "FIRST" : j == H - 1 ? "LAST" : "MIDDLE"),
		.PORT_A_RD_WIDTH(PORT_A_RD_WIDTH),
		.PORT_A_WR_WIDTH(PORT_A_WR_WIDTH),
		.PORT_A_WR_EN_WIDTH(PORT_A_WR_EN_WIDTH),
		.PORT_A_RD_USED(PORT_A_RD_USED),
		.PORT_A_WR_USED(PORT_A_WR_USED),
		.PORT_A_OPTION_WRITE_MODE(PORT_A_OPTION_WRITE_MODE),
		.PORT_A_RD_INIT_VALUE(PORT_A_RD_INIT_VALUE),
		.PORT_B_RD_WIDTH(PORT_B_RD_WIDTH),
		.PORT_B_WR_WIDTH(PORT_B_WR_WIDTH),
		.PORT_B_WR_EN_WIDTH(PORT_B_WR_EN_WIDTH),
		.PORT_B_RD_USED(PORT_B_RD_USED),
		.PORT_B_WR_USED(PORT_B_WR_USED),
		.PORT_B_OPTION_WRITE_MODE(PORT_B_OPTION_WRITE_MODE),
		.PORT_B_RD_INIT_VALUE(PORT_B_RD_INIT_VALUE)
	) m (
		.PORT_A_CLK(PORT_A_CLK),
		.PORT_A_CLK_EN(PORT_A_CLK_EN & (SEL_A | !HOLD_A)),
		.PORT_A_ADDR(PORT_A_ADDR),
		.PORT_A_WR_DATA(PORT_A_WR_DATA),
		.PORT_A_WR_EN(SEL_A ? PORT_A_WR_EN : {PORT_A_WR_EN_WIDTH{1'b0}}),
		.PORT_A_RD_DATA(RDA[PORT_A_RD_WIDTH*j +: PORT_A_RD_WIDTH]),
		.PORT_A_RD_SRST(PORT_A_RD_SRST),
		.PORT_B_CLK(PORT_B_CLK),
		.PORT_B_CLK_EN(PORT_B_CLK_EN & (SEL_B | !HOLD_B)),
		.PORT_B_ADDR(PORT_B_ADDR),
		.PORT_B_WR_DATA(PORT_B_WR_DATA),
		.PORT_B_WR_EN(SEL_B ? PORT_B_WR_EN : {PORT_B_WR_EN_WIDTH{1'b0}}),
		.PORT_B_RD_DATA(RDB[PORT_B_RD_WIDTH*j +: PORT_B_RD_WIDTH]),
		.PORT_B_RD_SRST(PORT_B_RD_SRST),
		.CASDOMUX_A(j != 0 && PORT_A_RD_USED && BANK_A < j),
		.CASDOMUXEN_A(j != 0 && PORT_A_RD_USED && PORT_A_CLK_EN && !HOLD_A),
		.CASDOMUX_B(j != 0 && PORT_B_RD_USED && BANK_B < j),
		.CASDOMUXEN_B(j != 0 && PORT_B_RD_USED && PORT_B_CLK_EN && !HOLD_B),
		.CASDIN_A(j == 0 || !PORT_A_RD_USED ? 32'b0 : CDA[32*P +: 32]),
		.CASDINP_A(j == 0 || !PORT_A_RD_USED ? 4'b0 : CDPA[4*P +: 4]),
		.CASDIN_B(j == 0 || !PORT_B_RD_USED ? 32'b0 : CDB[32*P +: 32]),
		.CASDINP_B(j == 0 || !PORT_B_RD_USED ? 4'b0 : CDPB[4*P +: 4]),
		.CASDOUT_A(CDA[32*j +: 32]),
		.CASDOUTP_A(CDPA[4*j +: 4]),
		.CASDOUT_B(CDB[32*j +: 32]),
		.CASDOUTP_B(CDPB[4*j +: 4])
	);
end
endgenerate

endmodule

// One block of a cascade: $__XILINX_BLOCKRAM_TDP_'s FULL mode with its bank of INIT, its place in the
// chain and the cascade pins.
module $__XILINX_BLOCKRAM_CASC_MEMBER_ (...);

parameter [36863:0] INIT = 0;
parameter ORDER_A = "NONE";
parameter ORDER_B = "NONE";

parameter PORT_A_RD_WIDTH = 1;
parameter PORT_A_WR_WIDTH = 1;
parameter PORT_A_WR_EN_WIDTH = 1;
parameter PORT_A_RD_USED = 1;
parameter PORT_A_WR_USED = 1;
parameter PORT_A_OPTION_WRITE_MODE = "NO_CHANGE";
parameter PORT_A_RD_INIT_VALUE = 0;

parameter PORT_B_RD_WIDTH = 1;
parameter PORT_B_WR_WIDTH = 1;
parameter PORT_B_WR_EN_WIDTH = 1;
parameter PORT_B_RD_USED = 0;
parameter PORT_B_WR_USED = 0;
parameter PORT_B_OPTION_WRITE_MODE = "NO_CHANGE";
parameter PORT_B_RD_INIT_VALUE = 0;

input PORT_A_CLK;
input PORT_A_CLK_EN;
input [15:0] PORT_A_ADDR;
input [PORT_A_WR_WIDTH-1:0] PORT_A_WR_DATA;
input [PORT_A_WR_EN_WIDTH-1:0] PORT_A_WR_EN;
output [PORT_A_RD_WIDTH-1:0] PORT_A_RD_DATA;
input PORT_A_RD_SRST;

input PORT_B_CLK;
input PORT_B_CLK_EN;
input [15:0] PORT_B_ADDR;
input [PORT_B_WR_WIDTH-1:0] PORT_B_WR_DATA;
input [PORT_B_WR_EN_WIDTH-1:0] PORT_B_WR_EN;
output [PORT_B_RD_WIDTH-1:0] PORT_B_RD_DATA;
input PORT_B_RD_SRST;

input CASDOMUX_A, CASDOMUXEN_A, CASDOMUX_B, CASDOMUXEN_B;
input [31:0] CASDIN_A, CASDIN_B;
input [3:0] CASDINP_A, CASDINP_B;
output [31:0] CASDOUT_A, CASDOUT_B;
output [3:0] CASDOUTP_A, CASDOUTP_B;

`include "brams_defs.vh"

`MAKE_DI(DI_A, DIP_A, PORT_A_WR_DATA)
`MAKE_DI(DI_B, DIP_B, PORT_B_WR_DATA)
`MAKE_DO(DO_A, DOP_A, PORT_A_RD_DATA)
`MAKE_DO(DO_B, DOP_B, PORT_B_RD_DATA)

wire [3:0] WE_A = {4{PORT_A_WR_EN}};
wire [3:0] WE_B = {4{PORT_B_WR_EN}};

RAMB36E5 #(
	`PARAMS_INIT_36
	`PARAMS_INITP_36
	`PARAMS_COMMON
	.CASCADE_ORDER_A(ORDER_A),
	.CASCADE_ORDER_B(ORDER_B)
) _TECHMAP_REPLACE_ (
	`PORTS_COMMON
	.ADDRARDADDR(PORT_A_ADDR[11:0]),
	.ADDRBWRADDR(PORT_B_ADDR[11:0]),
	.CASDOMUXA(CASDOMUX_A),
	.CASDOMUXB(CASDOMUX_B),
	.CASDOMUXEN_A(CASDOMUXEN_A),
	.CASDOMUXEN_B(CASDOMUXEN_B),
	.CASOREGIMUXA(1'b0),
	.CASOREGIMUXB(1'b0),
	.CASOREGIMUXEN_A(1'b0),
	.CASOREGIMUXEN_B(1'b0),
	.CASDINA(CASDIN_A),
	.CASDINB(CASDIN_B),
	.CASDINPA(CASDINP_A),
	.CASDINPB(CASDINP_B),
	.CASDOUTA(CASDOUT_A),
	.CASDOUTB(CASDOUT_B),
	.CASDOUTPA(CASDOUTP_A),
	.CASDOUTPB(CASDOUTP_B)
);

endmodule

module $__XILINX_BLOCKRAM_SDP_ (...);

parameter INIT = 0;
parameter OPTION_MODE = "FULL";
parameter OPTION_WRITE_MODE = "READ_FIRST";

parameter PORT_W_WIDTH = 1;
parameter PORT_W_WR_EN_WIDTH = 1;
parameter PORT_W_USED = 1;

parameter PORT_R_WIDTH = 1;
parameter PORT_R_USED = 0;
parameter PORT_R_RD_INIT_VALUE = 0;
parameter PORT_R_RD_SRST_VALUE = 0;

input PORT_W_CLK;
input PORT_W_CLK_EN;
input [15:0] PORT_W_ADDR;
input [PORT_W_WIDTH-1:0] PORT_W_WR_DATA;
input [PORT_W_WR_EN_WIDTH-1:0] PORT_W_WR_EN;

input PORT_R_CLK;
input PORT_R_CLK_EN;
input [15:0] PORT_R_ADDR;
output [PORT_R_WIDTH-1:0] PORT_R_RD_DATA;
input PORT_R_RD_SRST;

`include "brams_defs.vh"

`define PARAMS_COMMON \
	.WRITE_MODE_A(OPTION_WRITE_MODE), \
	.WRITE_MODE_B(OPTION_WRITE_MODE), \
	.READ_WIDTH_A(PORT_R_USED ? PORT_R_WIDTH : 0), \
	.READ_WIDTH_B(0), \
	.WRITE_WIDTH_A(0), \
	.WRITE_WIDTH_B(PORT_W_USED ? PORT_W_WIDTH : 0), \
	.DOA_REG(0), \
	.DOB_REG(0),

`define PORTS_COMMON \
	.CLKBWRCLK(PORT_W_CLK), \
	.CLKARDCLK(PORT_R_CLK), \
	.ENBWREN(PORT_W_CLK_EN), \
	.ENARDEN(PORT_R_CLK_EN), \
	.REGCEAREGCE(1'b0), \
	.REGCEB(1'b0), \
	.ARST_A(1'b0), \
	.ARST_B(1'b0), \
	.RSTRAMARSTRAM(PORT_R_RD_SRST), \
	.RSTRAMB(1'b0), \
	.RSTREGARSTREG(1'b0), \
	.RSTREGB(1'b0), \
	.WEA(0), \
	.WEBWE(PORT_W_WR_EN), \
	.SLEEP(1'b0),

`MAKE_DI(DI, DIP, PORT_W_WR_DATA)
`MAKE_DO(DO, DOP, PORT_R_RD_DATA)

generate

if (OPTION_MODE == "HALF") begin
	RAMB18E5 #(
		`PARAMS_INIT_18
		`PARAMS_INITP_18
		`PARAMS_COMMON
		.SRVAL_A(PORT_R_WIDTH == 36 ? ival(18, PORT_R_RD_INIT_VALUE[17:0]) : ival(PORT_R_WIDTH, PORT_R_RD_INIT_VALUE)),
		.SRVAL_B(PORT_R_WIDTH == 36 ? ival(18, PORT_R_RD_INIT_VALUE[35:18]) : 0),
	) _TECHMAP_REPLACE_ (
		`PORTS_COMMON
		.ADDRARDADDR(PORT_R_ADDR[10:0]),
		.ADDRBWRADDR(PORT_W_ADDR[10:0]),
		.DOUTADOUT(DO[15:0]),
		.DOUTBDOUT(DO[31:16]),
		.DOUTPADOUTP(DOP[1:0]),
		.DOUTPBDOUTP(DOP[3:2]),
		.DINADIN(DI[15:0]),
		.DINBDIN(PORT_W_WIDTH == 36 ? DI[31:16] : DI[15:0]),
		.DINPADINP(DIP[1:0]),
		.DINPBDINP(PORT_W_WIDTH == 36 ? DIP[3:2] : DIP[1:0]),
	);
end else if (OPTION_MODE == "FULL") begin
	RAMB36E5 #(
		`PARAMS_INIT_36
		`PARAMS_INITP_36
		`PARAMS_COMMON
		.SRVAL_A(PORT_R_WIDTH == 72 ? ival(36, PORT_R_RD_INIT_VALUE[35:0]) : ival(PORT_R_WIDTH, PORT_R_RD_INIT_VALUE)),
		.SRVAL_B(PORT_R_WIDTH == 72 ? ival(36, PORT_R_RD_INIT_VALUE[71:36]) : 0),
	) _TECHMAP_REPLACE_ (
		`PORTS_COMMON
		.ADDRARDADDR(PORT_R_ADDR[11:0]),
		.ADDRBWRADDR(PORT_W_ADDR[11:0]),
		.DOUTADOUT(DO[31:0]),
		.DOUTBDOUT(DO[63:32]),
		.DOUTPADOUTP(DOP[3:0]),
		.DOUTPBDOUTP(DOP[7:4]),
		.DINADIN(DI[31:0]),
		.DINBDIN(PORT_W_WIDTH == 72 ? DI[63:32] : DI[31:0]),
		.DINPADINP(DIP[3:0]),
		.DINPBDINP(PORT_W_WIDTH == 72 ? DIP[7:4] : DIP[3:0]),
	);
end

endgenerate

endmodule
