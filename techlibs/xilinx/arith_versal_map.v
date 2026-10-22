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

// Versal carry chains: one LUT6CY per chain bit (bit i on letter i % 8 of
// slice i / 8) and one LOOKAHEAD8 per slice, wired as Vivado wires them:
//
// - each LUT6CY takes the bit's inputs on I0..I3 and its carry-in on I4: the
//   chain's carry-in for letter A of the first slice, the previous slice's
//   COUTH for letter A of the others, the previous letter's O52 for B, D, F
//   and H, and the LOOKAHEAD8's COUTB, COUTD and COUTF for C, E and G;
// - its INIT holds two 5-input tables of I0..I4: O51 (the low half) is the
//   bit's sum p ^ c and O52 (the high half) its carry-out g | (p & c), where
//   p (propagate) and g (generate) are functions of I0..I3 that are never
//   both high; PROP and GE read the tables at c = 0 (p and g) and feed the
//   LOOKAHEAD8, whose COUTH is the next slice's CIN;
// - the first slice has LOOKB = FALSE, every other pair of letters in use
//   has its lookahead on; letters of a partial last slice that hold no bit
//   have their LOOKAHEAD8 inputs tied low and their pair's lookahead off.
//
// A bit's carry-out (CO) is its O52 on letters A, C, E and G and the
// LOOKAHEAD8's COUTB, COUTD, COUTF or COUTH on the others.
//
// The chain bits are adder bits ($alu: a, b on I2, I3, a non-constant B
// inversion on I1), carry-unit bits ($lcu: P, G on I2, I3) or, as Vivado maps
// comparisons, two operand bits per letter ($lt, $le, $gt, $ge: p = the two
// bit pairs are equal, g = greater). Unused inputs are tied high.
//
// Within a slice the LOOKAHEAD8 and the LUT6CYs feed each other (COUTB into
// letter C's I4, letter C's O52 back into CYC), so for abc9 each slice is one
// $__XILINX_CARRY8_VERSAL box (abc9_model.v, which has its timing). This file
// builds chains of those boxes (synth_xilinx maps comparisons with it in its
// coarse step, before alumacc turns them into $alu, and $alu and $lcu in its
// fine step); with _VERSAL_EXPAND_CARRY8 defined (after abc9) it expands the
// boxes into the primitives.

`ifndef _VERSAL_EXPAND_CARRY8

// Narrower $alu and $lcu cells stay in LUTs (as for the other families).
`ifndef VERSAL_CARRY_MIN_WIDTH
`define VERSAL_CARRY_MIN_WIDTH 3
`endif

(* techmap_celltype = "$alu" *)
module _80_versal_alu (A, B, CI, BI, X, Y, CO);
	parameter A_SIGNED = 0;
	parameter B_SIGNED = 0;
	parameter A_WIDTH = 1;
	parameter B_WIDTH = 1;
	parameter Y_WIDTH = 1;
	parameter _TECHMAP_CONSTVAL_CI_ = 0;
	parameter _TECHMAP_CONSTMSK_CI_ = 0;
	parameter _TECHMAP_CONSTVAL_BI_ = 0;
	parameter _TECHMAP_CONSTMSK_BI_ = 0;

	(* force_downto *)
	input [A_WIDTH-1:0] A;
	(* force_downto *)
	input [B_WIDTH-1:0] B;
	(* force_downto *)
	output [Y_WIDTH-1:0] X, Y;

	input CI, BI;
	(* force_downto *)
	output [Y_WIDTH-1:0] CO;

	wire _TECHMAP_FAIL_ = Y_WIDTH < `VERSAL_CARRY_MIN_WIDTH;

	localparam BI_CONST = _TECHMAP_CONSTMSK_BI_ == 1;
	localparam BI_VALUE = _TECHMAP_CONSTVAL_BI_ == 1;

	// I1 = BI (unless constant), I2 = a, I3 = b: p = a ^ b', g = a & b', b'
	// being b inverted by BI.
	function [63:0] alu_init;
		input bi_const, bi_value;
		integer k;
		reg i1, a, b, c, bb, p, g;
		begin
			for (k = 0; k < 64; k = k + 1) begin
				i1 = k[1]; a = k[2]; b = k[3]; c = k[4];
				bb = b ^ (bi_const ? bi_value : i1);
				p = a ^ bb;
				g = a & bb;
				alu_init[k] = k[5] ? (g | (p & c)) : (p ^ c);
			end
		end
	endfunction

	localparam [63:0] INIT = alu_init(BI_CONST, BI_VALUE);

	(* force_downto *)
	wire [Y_WIDTH-1:0] A_buf, B_buf;
	\$pos #(.A_SIGNED(A_SIGNED), .A_WIDTH(A_WIDTH), .Y_WIDTH(Y_WIDTH)) A_conv (.A(A), .Y(A_buf));
	\$pos #(.A_SIGNED(B_SIGNED), .A_WIDTH(B_WIDTH), .Y_WIDTH(Y_WIDTH)) B_conv (.A(B), .Y(B_buf));

	// X is only read for comparisons (the carry chain cannot give it to the fabric).
	assign X = A_buf ^ (BI ? ~B_buf : B_buf);

	\$__versal_carry #(.WIDTH(Y_WIDTH), .INIT({Y_WIDTH{INIT}})) _TECHMAP_REPLACE_ (
		.I0({Y_WIDTH{1'b1}}),
		.I1(BI_CONST ? {Y_WIDTH{1'b1}} : {Y_WIDTH{BI}}),
		.I2(A_buf),
		.I3(B_buf),
		.CI(CI),
		.Y(Y),
		.CO(CO)
	);
endmodule

(* techmap_celltype = "$lcu" *)
module _80_versal_lcu (P, G, CI, CO);
	parameter WIDTH = 2;

	(* force_downto *)
	input [WIDTH-1:0] P, G;
	input CI;

	(* force_downto *)
	output [WIDTH-1:0] CO;

	wire _TECHMAP_FAIL_ = WIDTH < `VERSAL_CARRY_MIN_WIDTH;

	// I2 = P, I3 = G (which may overlap): p = P & ~G, g = G.
	function [63:0] lcu_init;
		input dummy;
		integer k;
		reg p, g, c, prop;
		begin
			for (k = 0; k < 64; k = k + 1) begin
				p = k[2]; g = k[3]; c = k[4];
				prop = p & ~g;
				lcu_init[k] = k[5] ? (g | (p & c)) : (prop ^ c);
			end
		end
	endfunction

	localparam [63:0] INIT = lcu_init(1'b0);

	(* force_downto *)
	wire [WIDTH-1:0] unused_y;

	\$__versal_carry #(.WIDTH(WIDTH), .INIT({WIDTH{INIT}})) _TECHMAP_REPLACE_ (
		.I0({WIDTH{1'b1}}),
		.I1({WIDTH{1'b1}}),
		.I2(P),
		.I3(G),
		.CI(CI),
		.Y(unused_y),
		.CO(CO)
	);
endmodule

// Comparisons, as Vivado maps them: two bits of each operand per letter (x on
// I0 and I1, y on I2 and I3), from the low end; the carry out of the top
// letter is x > y (carry-in low) or x >= y (carry-in high). A signed
// comparison inverts both sign bits. Comparisons of 2 bits or fewer, and
// those with a constant operand that fit a LUT, are left to the LUT mapping
// (cmp2lut).
(* techmap_celltype = "$lt $le $gt $ge" *)
module _80_versal_cmp (A, B, Y);
	parameter A_SIGNED = 0;
	parameter B_SIGNED = 0;
	parameter A_WIDTH = 1;
	parameter B_WIDTH = 1;
	parameter Y_WIDTH = 1;
	parameter _TECHMAP_CELLTYPE_ = "";
	parameter _TECHMAP_CONSTMSK_A_ = 0;
	parameter _TECHMAP_CONSTMSK_B_ = 0;

	(* force_downto *)
	input [A_WIDTH-1:0] A;
	(* force_downto *)
	input [B_WIDTH-1:0] B;
	(* force_downto *)
	output [Y_WIDTH-1:0] Y;

	// Yosys compares signed only when both operands are signed.
	localparam SIGNED = A_SIGNED && B_SIGNED;
	localparam N = A_WIDTH > B_WIDTH ? A_WIDTH : B_WIDTH;
	localparam L = (N + 1) / 2;
	localparam CONST_OPERAND = &_TECHMAP_CONSTMSK_A_ || &_TECHMAP_CONSTMSK_B_;

`ifdef LUT_WIDTH
	localparam LUT_INPUTS = `LUT_WIDTH;
`else
	localparam LUT_INPUTS = 6;
`endif

	wire _TECHMAP_FAIL_ = N <= 2 || (CONST_OPERAND && N <= LUT_INPUTS);

	// x > y for $gt and $ge, y > x for $lt and $le; >= for $ge and $le.
	localparam SWAP = _TECHMAP_CELLTYPE_ == "$lt" || _TECHMAP_CELLTYPE_ == "$le";
	localparam OR_EQUAL = _TECHMAP_CELLTYPE_ == "$ge" || _TECHMAP_CELLTYPE_ == "$le";

	// A letter's table: x = {I1, I0}, y = {I3, I2}, inv0/inv1 inverting bit 0/1
	// of both (the sign bit); p = (x == y), g = (x > y).
	function [63:0] cmp_init;
		input inv0, inv1;
		integer k;
		reg [1:0] x, y;
		reg c, p, g;
		begin
			for (k = 0; k < 64; k = k + 1) begin
				x = {k[1] ^ inv1, k[0] ^ inv0};
				y = {k[3] ^ inv1, k[2] ^ inv0};
				c = k[4];
				p = x == y;
				g = x > y;
				cmp_init[k] = k[5] ? (g | (p & c)) : (p ^ c);
			end
		end
	endfunction

	function [64*L-1:0] cmp_inits;
		input dummy;
		integer j;
		begin
			for (j = 0; j < L; j = j + 1)
				cmp_inits[64*j +: 64] = cmp_init(SIGNED && j == (N - 1) / 2 && (N - 1) % 2 == 0,
				                                 SIGNED && j == (N - 1) / 2 && (N - 1) % 2 == 1);
		end
	endfunction

	(* force_downto *)
	wire [N-1:0] a, b;
	\$pos #(.A_SIGNED(SIGNED), .A_WIDTH(A_WIDTH), .Y_WIDTH(N)) A_conv (.A(A), .Y(a));
	\$pos #(.A_SIGNED(SIGNED), .A_WIDTH(B_WIDTH), .Y_WIDTH(N)) B_conv (.A(B), .Y(b));

	// Operands padded to 2L bits: an odd width's top letter compares a low bit
	// pair, which is equal.
	(* force_downto *)
	wire [2*L-1:0] x = SWAP ? b : a, y = SWAP ? a : b;
	(* force_downto *)
	wire [L-1:0] co, unused_y;

	genvar j;
	(* force_downto *)
	wire [L-1:0] x0, x1, y0, y1;
	generate for (j = 0; j < L; j = j + 1) begin:letters
		assign x0[j] = x[2*j];
		assign x1[j] = x[2*j+1];
		assign y0[j] = y[2*j];
		assign y1[j] = y[2*j+1];
	end endgenerate

	\$__versal_carry #(.WIDTH(L), .INIT(cmp_inits(1'b0))) _TECHMAP_REPLACE_ (
		.I0(x0),
		.I1(x1),
		.I2(y0),
		.I3(y1),
		.CI(OR_EQUAL ? 1'b1 : 1'b0),
		.Y(unused_y),
		.CO(co)
	);

	assign Y = {{(Y_WIDTH-1){1'b0}}, co[L-1]};
endmodule

// The chain itself: a box per slice, each slice's carry-in the previous one's
// COUTH. Bit i's table is INIT[64*i +: 64].
(* techmap_celltype = "$__versal_carry" *)
module _80_versal_carry (I0, I1, I2, I3, CI, Y, CO);
	parameter WIDTH = 8;
	parameter [64*WIDTH-1:0] INIT = 0;

	(* force_downto *)
	input [WIDTH-1:0] I0, I1, I2, I3;
	input CI;
	(* force_downto *)
	output [WIDTH-1:0] Y, CO;

	localparam SLICES = (WIDTH + 7) / 8;
	localparam [512*SLICES-1:0] INITS = INIT;

	(* force_downto *)
	wire [SLICES*8-1:0] i0 = I0, i1 = I1, i2 = I2, i3 = I3, y, co;
	assign Y = y[WIDTH-1:0];
	assign CO = co[WIDTH-1:0];

	genvar s;
	generate for (s = 0; s < SLICES; s = s + 1) begin:slices
		\$__XILINX_CARRY8_VERSAL #(
			.INIT(INITS[512*s +: 512]),
			.FIRST(s == 0),
			.WIDTH(WIDTH - 8*s > 8 ? 8 : WIDTH - 8*s)
		) slice (
			.I0(i0[8*s+7:8*s]),
			.I1(i1[8*s+7:8*s]),
			.I2(i2[8*s+7:8*s]),
			.I3(i3[8*s+7:8*s]),
			.CI(s == 0 ? CI : co[8*s-1]),
			.O(y[8*s+7:8*s]),
			.CO(co[8*s+7:8*s])
		);
	end endgenerate
endmodule

`else

// A slice: LUT6CYs for its WIDTH letters in use and the LOOKAHEAD8.
(* techmap_celltype = "$__XILINX_CARRY8_VERSAL" *)
module _90_xilinx_carry8_versal (I0, I1, I2, I3, CI, O, CO);
	parameter [511:0] INIT = 0;
	parameter FIRST = 0;
	parameter WIDTH = 8;

	input [7:0] I0, I1, I2, I3;
	input CI;
	output [7:0] O, CO;

	wire [7:0] o52, prop, ge;
	wire [3:0] cout;

	genvar i;
	generate for (i = 0; i < 8; i = i + 1) begin:bits
		if (i < WIDTH) begin
			wire cin;
			if (i == 0)
				assign cin = CI;
			else if (i % 2 == 1)
				assign cin = o52[i - 1];
			else
				assign cin = cout[i/2 - 1];
			LUT6CY #(.INIT(INIT[64*i +: 64])) lut (
				.I0(I0[i]),
				.I1(I1[i]),
				.I2(I2[i]),
				.I3(I3[i]),
				.I4(cin),
				.O51(O[i]),
				.O52(o52[i]),
				.PROP(prop[i]),
				.GE(ge[i])
			);
			assign CO[i] = i % 2 == 0 ? o52[i] : cout[i/2];
		end else begin
			// No bit here: the LOOKAHEAD8 inputs are tied low, and so are the
			// outputs (as the box's model has them for abc9).
			assign o52[i] = 1'b0;
			assign prop[i] = 1'b0;
			assign ge[i] = 1'b0;
			assign O[i] = 1'b0;
			assign CO[i] = 1'b0;
		end
	end endgenerate

	// A pair's lookahead is on when its first letter holds a bit, except in
	// the first slice, whose A/B pair has it off (as Vivado sets it). Kept even
	// when nothing reads its carry-outs, as Vivado keeps it: every slice of a
	// chain has its LOOKAHEAD8.
	(* keep *)
	LOOKAHEAD8 #(
		.LOOKB(FIRST ? "FALSE" : "TRUE"),
		.LOOKD(WIDTH > 2 ? "TRUE" : "FALSE"),
		.LOOKF(WIDTH > 4 ? "TRUE" : "FALSE"),
		.LOOKH(WIDTH > 6 ? "TRUE" : "FALSE")
	) la (
		.CIN(CI),
		.CYA(o52[0]), .CYB(o52[1]), .CYC(o52[2]), .CYD(o52[3]),
		.CYE(o52[4]), .CYF(o52[5]), .CYG(o52[6]), .CYH(o52[7]),
		.GEA(ge[0]), .GEB(ge[1]), .GEC(ge[2]), .GED(ge[3]),
		.GEE(ge[4]), .GEF(ge[5]), .GEG(ge[6]), .GEH(ge[7]),
		.PROPA(prop[0]), .PROPB(prop[1]), .PROPC(prop[2]), .PROPD(prop[3]),
		.PROPE(prop[4]), .PROPF(prop[5]), .PROPG(prop[6]), .PROPH(prop[7]),
		.COUTB(cout[0]), .COUTD(cout[1]), .COUTF(cout[2]), .COUTH(cout[3])
	);
endmodule

`endif
