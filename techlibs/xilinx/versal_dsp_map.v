// A signed 27x24 multiply on a DSP58, set up as Vivado sets one up on Versal
// (a 16x16 signed multiply, xcv80, 2026.1): P = M (OPMODE 000000101), the
// multiplier on A and B, every register off but ADREG, CREG and DREG, whose
// unused C and D inputs are tied high, and the clock enables of the
// multiplier (CEM) and product (CEP) registers high. xilinx_dsp packs the
// operand, multiplier and product registers.
module \$__MUL27X24 (input [26:0] A, input [23:0] B, output [50:0] Y);
	parameter A_SIGNED = 0;
	parameter B_SIGNED = 0;
	parameter A_WIDTH = 0;
	parameter B_WIDTH = 0;
	parameter Y_WIDTH = 0;

	wire [57:0] P_58;
	DSP58 #(
		.ACASCREG(0),
		.ADREG(1),
		.ALUMODEREG(0),
		.AMULTSEL("A"),
		.AREG(0),
		.AUTORESET_PATDET("NO_RESET"),
		.AUTORESET_PRIORITY("RESET"),
		.A_INPUT("DIRECT"),
		.BCASCREG(0),
		.BMULTSEL("B"),
		.BREG(0),
		.B_INPUT("DIRECT"),
		.CARRYINREG(0),
		.CARRYINSELREG(0),
		.CREG(1),
		.DREG(1),
		.DSP_MODE("INT24"),
		.INMODEREG(0),
		.MASK(58'h3FFFFFFFFFFFFFF),
		.MREG(0),
		.OPMODEREG(0),
		.PATTERN(58'h000000000000000),
		.PREADDINSEL("A"),
		.PREG(0),
		.RESET_MODE("SYNC"),
		.RND(58'h000000000000000),
		.SEL_MASK("MASK"),
		.SEL_PATTERN("PATTERN"),
		.USE_MULT("MULTIPLY"),
		.USE_PATTERN_DETECT("NO_PATDET"),
		.USE_SIMD("ONE58"),
		.USE_WIDEXOR("FALSE"),
		.XORSIMD("XOR24_34_58_116")
	) _TECHMAP_REPLACE_ (
		.A({{7{A[26]}}, A}),
		.B(B),
		.C({58{1'b1}}),
		.D({27{1'b1}}),
		.P(P_58),

		.OPMODE(9'b000000101),
		.INMODE(5'b00000),
		.ALUMODE(4'b0000),
		.CARRYINSEL(3'b000),
		.NEGATE(3'b000),

		.ACIN(34'b0),
		.BCIN(24'b0),
		.PCIN(58'b0),
		.CARRYIN(1'b0),
		.CARRYCASCIN(1'b0),
		.MULTSIGNIN(1'b0),
		.ASYNC_RST(1'b0),

		.CEA1(1'b0),
		.CEA2(1'b0),
		.CEAD(1'b0),
		.CEALUMODE(1'b0),
		.CEB1(1'b0),
		.CEB2(1'b0),
		.CEC(1'b0),
		.CECARRYIN(1'b0),
		.CECTRL(1'b0),
		.CED(1'b0),
		.CEINMODE(1'b0),
		.CEM(1'b1),
		.CEP(1'b1),

		.RSTA(1'b0),
		.RSTALLCARRYIN(1'b0),
		.RSTALUMODE(1'b0),
		.RSTB(1'b0),
		.RSTC(1'b0),
		.RSTCTRL(1'b0),
		.RSTD(1'b0),
		.RSTINMODE(1'b0),
		.RSTM(1'b0),
		.RSTP(1'b0)
	);
	assign Y = P_58;
endmodule
