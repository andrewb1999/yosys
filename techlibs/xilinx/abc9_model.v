/*
 *  yosys -- Yosys Open SYnthesis Suite
 *
 *  Copyright (C) 2012  Claire Xenia Wolf <claire@yosyshq.com>
 *                2019  Eddie Hung    <eddie@fpgeh.com>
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

// ============================================================================

// Box containing MUXF7.[AB] + MUXF8,
//   Necessary to make these an atomic unit so that
//   ABC cannot optimise just one of the MUXF7 away
//   and expect to save on its delay
(* abc9_box, lib_whitebox *)
module \$__XILINX_MUXF78 (output O, input I0, I1, I2, I3, S0, S1);
  assign O = S1 ? (S0 ? I3 : I2)
                : (S0 ? I1 : I0);
  `ifdef TIMING
  specify
    (I0 => O) = 294;
    (I1 => O) = 297;
    (I2 => O) = 311;
    (I3 => O) = 317;
    (S0 => O) = 390;
    (S1 => O) = 273;
  endspecify
  `endif // TIMING
endmodule

// Box for a Versal carry slice (arith_versal_map.v): the LUT6CYs of its WIDTH
// letters in use and the LOOKAHEAD8, which abc9 cannot take as separate boxes
// since they feed each other within the slice. Letter i's LUT6CY takes
// I0[i]..I3[i] and its table is INIT[64*i +: 64]; O[i] is its sum (O51) and
// CO[i] its carry-out; CI is the slice's carry-in and CO[7] its carry-out
// (COUTH). The tables arith_versal_map.v gives the LUT6CYs (their PROP and GE
// never both high) make the slice the ripple below, O52 being each letter's
// carry-out; the outputs of letters past WIDTH are low.
//
// Delays: Vivado's (2026.1, xcv80 -2MHP, slow max) median LUT6CY and
// LOOKAHEAD8 arcs and dedicated wires within the slice, through the longest
// path from each input to each output. I0..I3 come from the fabric, and abc9
// adds no wire delay at box inputs: their delays include the 200 ps wire
// delay synth_xilinx gives abc9 for Versal (-W). The first slice of a chain
// has the lookahead of its A/B pair off (LOOKB = FALSE), which slows several
// paths.
(* abc9_box, lib_whitebox *)
module \$__XILINX_CARRY8_VERSAL (
  output [7:0] O,
  (* abc9_carry *)
  output [7:0] CO,
  input [7:0] I0, I1, I2, I3,
  (* abc9_carry *)
  input CI
);
  parameter [511:0] INIT = 0;
  parameter FIRST = 0;
  parameter WIDTH = 8;
  wire [8:0] c = {CO, CI};
  genvar i;
  for (i = 0; i < 8; i = i + 1) begin:bits
    // Letters past WIDTH hold no LUT6CY: low, as the expansion drives them
    // (abc9 may use any output it is told the function of).
    wire [63:0] t = INIT[64*i +: 64];
    assign O[i] = i < WIDTH ? t[{1'b0, c[i], I3[i], I2[i], I1[i], I0[i]}] : 1'b0;
    assign CO[i] = i < WIDTH ? t[{1'b1, c[i], I3[i], I2[i], I1[i], I0[i]}] : 1'b0;
  end
  specify
    (I0[0] => O[0]) = 297;
    (I0[0] => O[1]) = 368;
    (I0[0] => O[2]) = FIRST ? 492 : 442;
    (I0[0] => O[3]) = FIRST ? 565 : 515;
    (I0[0] => O[4]) = FIRST ? 552 : 506;
    (I0[0] => O[5]) = FIRST ? 625 : 579;
    (I0[0] => O[6]) = FIRST ? 575 : 528;
    (I0[0] => O[7]) = FIRST ? 648 : 601;
    (I0[0] => CO[0]) = 289;
    (I0[0] => CO[1]) = FIRST ? 415 : 365;
    (I0[0] => CO[2]) = FIRST ? 486 : 436;
    (I0[0] => CO[3]) = FIRST ? 475 : 429;
    (I0[0] => CO[4]) = FIRST ? 546 : 500;
    (I0[0] => CO[5]) = FIRST ? 498 : 451;
    (I0[0] => CO[6]) = FIRST ? 569 : 522;
    (I0[0] => CO[7]) = FIRST ? 531 : 455;
    (I0[1] => O[1]) = 297;
    (I0[1] => O[2]) = FIRST ? 419 : 449;
    (I0[1] => O[3]) = FIRST ? 492 : 522;
    (I0[1] => O[4]) = FIRST ? 479 : 513;
    (I0[1] => O[5]) = FIRST ? 552 : 586;
    (I0[1] => O[6]) = FIRST ? 502 : 536;
    (I0[1] => O[7]) = FIRST ? 575 : 609;
    (I0[1] => CO[1]) = FIRST ? 342 : 372;
    (I0[1] => CO[2]) = FIRST ? 413 : 443;
    (I0[1] => CO[3]) = FIRST ? 402 : 436;
    (I0[1] => CO[4]) = FIRST ? 473 : 507;
    (I0[1] => CO[5]) = FIRST ? 425 : 459;
    (I0[1] => CO[6]) = FIRST ? 496 : 530;
    (I0[1] => CO[7]) = 464;
    (I0[2] => O[2]) = 297;
    (I0[2] => O[3]) = 368;
    (I0[2] => O[4]) = 497;
    (I0[2] => O[5]) = 570;
    (I0[2] => O[6]) = 520;
    (I0[2] => O[7]) = 593;
    (I0[2] => CO[2]) = 289;
    (I0[2] => CO[3]) = 420;
    (I0[2] => CO[4]) = 491;
    (I0[2] => CO[5]) = 443;
    (I0[2] => CO[6]) = 514;
    (I0[2] => CO[7]) = 445;
    (I0[3] => O[3]) = 297;
    (I0[3] => O[4]) = 501;
    (I0[3] => O[5]) = 574;
    (I0[3] => O[6]) = 523;
    (I0[3] => O[7]) = 596;
    (I0[3] => CO[3]) = 424;
    (I0[3] => CO[4]) = 495;
    (I0[3] => CO[5]) = 446;
    (I0[3] => CO[6]) = 517;
    (I0[3] => CO[7]) = 450;
    (I0[4] => O[4]) = 297;
    (I0[4] => O[5]) = 368;
    (I0[4] => O[6]) = 464;
    (I0[4] => O[7]) = 537;
    (I0[4] => CO[4]) = 289;
    (I0[4] => CO[5]) = 387;
    (I0[4] => CO[6]) = 458;
    (I0[4] => CO[7]) = 417;
    (I0[5] => O[5]) = 297;
    (I0[5] => O[6]) = 469;
    (I0[5] => O[7]) = 542;
    (I0[5] => CO[5]) = 392;
    (I0[5] => CO[6]) = 463;
    (I0[5] => CO[7]) = 422;
    (I0[6] => O[6]) = 297;
    (I0[6] => O[7]) = 368;
    (I0[6] => CO[6]) = 289;
    (I0[6] => CO[7]) = 411;
    (I0[7] => O[7]) = 297;
    (I0[7] => CO[7]) = 416;
    (I1[0] => O[0]) = 296;
    (I1[0] => O[1]) = 367;
    (I1[0] => O[2]) = FIRST ? 491 : 441;
    (I1[0] => O[3]) = FIRST ? 564 : 514;
    (I1[0] => O[4]) = FIRST ? 551 : 505;
    (I1[0] => O[5]) = FIRST ? 624 : 578;
    (I1[0] => O[6]) = FIRST ? 574 : 527;
    (I1[0] => O[7]) = FIRST ? 647 : 600;
    (I1[0] => CO[0]) = 288;
    (I1[0] => CO[1]) = FIRST ? 414 : 364;
    (I1[0] => CO[2]) = FIRST ? 485 : 435;
    (I1[0] => CO[3]) = FIRST ? 474 : 428;
    (I1[0] => CO[4]) = FIRST ? 545 : 499;
    (I1[0] => CO[5]) = FIRST ? 497 : 450;
    (I1[0] => CO[6]) = FIRST ? 568 : 521;
    (I1[0] => CO[7]) = FIRST ? 530 : 454;
    (I1[1] => O[1]) = 296;
    (I1[1] => O[2]) = FIRST ? 418 : 448;
    (I1[1] => O[3]) = FIRST ? 491 : 521;
    (I1[1] => O[4]) = FIRST ? 478 : 512;
    (I1[1] => O[5]) = FIRST ? 551 : 585;
    (I1[1] => O[6]) = FIRST ? 501 : 535;
    (I1[1] => O[7]) = FIRST ? 574 : 608;
    (I1[1] => CO[1]) = FIRST ? 341 : 371;
    (I1[1] => CO[2]) = FIRST ? 412 : 442;
    (I1[1] => CO[3]) = FIRST ? 401 : 435;
    (I1[1] => CO[4]) = FIRST ? 472 : 506;
    (I1[1] => CO[5]) = FIRST ? 424 : 458;
    (I1[1] => CO[6]) = FIRST ? 495 : 529;
    (I1[1] => CO[7]) = 463;
    (I1[2] => O[2]) = 296;
    (I1[2] => O[3]) = 367;
    (I1[2] => O[4]) = 496;
    (I1[2] => O[5]) = 569;
    (I1[2] => O[6]) = 519;
    (I1[2] => O[7]) = 592;
    (I1[2] => CO[2]) = 288;
    (I1[2] => CO[3]) = 419;
    (I1[2] => CO[4]) = 490;
    (I1[2] => CO[5]) = 442;
    (I1[2] => CO[6]) = 513;
    (I1[2] => CO[7]) = 444;
    (I1[3] => O[3]) = 296;
    (I1[3] => O[4]) = 500;
    (I1[3] => O[5]) = 573;
    (I1[3] => O[6]) = 522;
    (I1[3] => O[7]) = 595;
    (I1[3] => CO[3]) = 423;
    (I1[3] => CO[4]) = 494;
    (I1[3] => CO[5]) = 445;
    (I1[3] => CO[6]) = 516;
    (I1[3] => CO[7]) = 449;
    (I1[4] => O[4]) = 296;
    (I1[4] => O[5]) = 367;
    (I1[4] => O[6]) = 463;
    (I1[4] => O[7]) = 536;
    (I1[4] => CO[4]) = 288;
    (I1[4] => CO[5]) = 386;
    (I1[4] => CO[6]) = 457;
    (I1[4] => CO[7]) = 416;
    (I1[5] => O[5]) = 296;
    (I1[5] => O[6]) = 468;
    (I1[5] => O[7]) = 541;
    (I1[5] => CO[5]) = 391;
    (I1[5] => CO[6]) = 462;
    (I1[5] => CO[7]) = 421;
    (I1[6] => O[6]) = 296;
    (I1[6] => O[7]) = 367;
    (I1[6] => CO[6]) = 288;
    (I1[6] => CO[7]) = 410;
    (I1[7] => O[7]) = 296;
    (I1[7] => CO[7]) = 415;
    (I2[0] => O[0]) = 294;
    (I2[0] => O[1]) = 366;
    (I2[0] => O[2]) = FIRST ? 490 : 437;
    (I2[0] => O[3]) = FIRST ? 563 : 510;
    (I2[0] => O[4]) = FIRST ? 550 : 501;
    (I2[0] => O[5]) = FIRST ? 623 : 574;
    (I2[0] => O[6]) = FIRST ? 573 : 523;
    (I2[0] => O[7]) = FIRST ? 646 : 596;
    (I2[0] => CO[0]) = 287;
    (I2[0] => CO[1]) = FIRST ? 413 : 360;
    (I2[0] => CO[2]) = FIRST ? 484 : 431;
    (I2[0] => CO[3]) = FIRST ? 473 : 424;
    (I2[0] => CO[4]) = FIRST ? 544 : 495;
    (I2[0] => CO[5]) = FIRST ? 496 : 446;
    (I2[0] => CO[6]) = FIRST ? 567 : 517;
    (I2[0] => CO[7]) = FIRST ? 529 : 450;
    (I2[1] => O[1]) = 294;
    (I2[1] => O[2]) = FIRST ? 417 : 444;
    (I2[1] => O[3]) = FIRST ? 490 : 517;
    (I2[1] => O[4]) = FIRST ? 477 : 508;
    (I2[1] => O[5]) = FIRST ? 550 : 581;
    (I2[1] => O[6]) = FIRST ? 500 : 531;
    (I2[1] => O[7]) = FIRST ? 573 : 604;
    (I2[1] => CO[1]) = FIRST ? 340 : 367;
    (I2[1] => CO[2]) = FIRST ? 411 : 438;
    (I2[1] => CO[3]) = FIRST ? 400 : 431;
    (I2[1] => CO[4]) = FIRST ? 471 : 502;
    (I2[1] => CO[5]) = FIRST ? 423 : 454;
    (I2[1] => CO[6]) = FIRST ? 494 : 525;
    (I2[1] => CO[7]) = 459;
    (I2[2] => O[2]) = 294;
    (I2[2] => O[3]) = 366;
    (I2[2] => O[4]) = 492;
    (I2[2] => O[5]) = 565;
    (I2[2] => O[6]) = 515;
    (I2[2] => O[7]) = 588;
    (I2[2] => CO[2]) = 287;
    (I2[2] => CO[3]) = 415;
    (I2[2] => CO[4]) = 486;
    (I2[2] => CO[5]) = 438;
    (I2[2] => CO[6]) = 509;
    (I2[2] => CO[7]) = 440;
    (I2[3] => O[3]) = 294;
    (I2[3] => O[4]) = 496;
    (I2[3] => O[5]) = 569;
    (I2[3] => O[6]) = 518;
    (I2[3] => O[7]) = 591;
    (I2[3] => CO[3]) = 419;
    (I2[3] => CO[4]) = 490;
    (I2[3] => CO[5]) = 441;
    (I2[3] => CO[6]) = 512;
    (I2[3] => CO[7]) = 445;
    (I2[4] => O[4]) = 294;
    (I2[4] => O[5]) = 366;
    (I2[4] => O[6]) = 459;
    (I2[4] => O[7]) = 532;
    (I2[4] => CO[4]) = 287;
    (I2[4] => CO[5]) = 382;
    (I2[4] => CO[6]) = 453;
    (I2[4] => CO[7]) = 412;
    (I2[5] => O[5]) = 294;
    (I2[5] => O[6]) = 464;
    (I2[5] => O[7]) = 537;
    (I2[5] => CO[5]) = 387;
    (I2[5] => CO[6]) = 458;
    (I2[5] => CO[7]) = 417;
    (I2[6] => O[6]) = 294;
    (I2[6] => O[7]) = 366;
    (I2[6] => CO[6]) = 287;
    (I2[6] => CO[7]) = 406;
    (I2[7] => O[7]) = 294;
    (I2[7] => CO[7]) = 411;
    (I3[0] => O[0]) = 292;
    (I3[0] => O[1]) = 366;
    (I3[0] => O[2]) = FIRST ? 490 : 435;
    (I3[0] => O[3]) = FIRST ? 563 : 508;
    (I3[0] => O[4]) = FIRST ? 550 : 499;
    (I3[0] => O[5]) = FIRST ? 623 : 572;
    (I3[0] => O[6]) = FIRST ? 573 : 521;
    (I3[0] => O[7]) = FIRST ? 646 : 594;
    (I3[0] => CO[0]) = 287;
    (I3[0] => CO[1]) = FIRST ? 413 : 358;
    (I3[0] => CO[2]) = FIRST ? 484 : 429;
    (I3[0] => CO[3]) = FIRST ? 473 : 422;
    (I3[0] => CO[4]) = FIRST ? 544 : 493;
    (I3[0] => CO[5]) = FIRST ? 496 : 444;
    (I3[0] => CO[6]) = FIRST ? 567 : 515;
    (I3[0] => CO[7]) = FIRST ? 529 : 448;
    (I3[1] => O[1]) = 292;
    (I3[1] => O[2]) = FIRST ? 417 : 442;
    (I3[1] => O[3]) = FIRST ? 490 : 515;
    (I3[1] => O[4]) = FIRST ? 477 : 506;
    (I3[1] => O[5]) = FIRST ? 550 : 579;
    (I3[1] => O[6]) = FIRST ? 500 : 529;
    (I3[1] => O[7]) = FIRST ? 573 : 602;
    (I3[1] => CO[1]) = FIRST ? 340 : 365;
    (I3[1] => CO[2]) = FIRST ? 411 : 436;
    (I3[1] => CO[3]) = FIRST ? 400 : 429;
    (I3[1] => CO[4]) = FIRST ? 471 : 500;
    (I3[1] => CO[5]) = FIRST ? 423 : 452;
    (I3[1] => CO[6]) = FIRST ? 494 : 523;
    (I3[1] => CO[7]) = 457;
    (I3[2] => O[2]) = 292;
    (I3[2] => O[3]) = 366;
    (I3[2] => O[4]) = 490;
    (I3[2] => O[5]) = 563;
    (I3[2] => O[6]) = 513;
    (I3[2] => O[7]) = 586;
    (I3[2] => CO[2]) = 287;
    (I3[2] => CO[3]) = 413;
    (I3[2] => CO[4]) = 484;
    (I3[2] => CO[5]) = 436;
    (I3[2] => CO[6]) = 507;
    (I3[2] => CO[7]) = 438;
    (I3[3] => O[3]) = 292;
    (I3[3] => O[4]) = 494;
    (I3[3] => O[5]) = 567;
    (I3[3] => O[6]) = 516;
    (I3[3] => O[7]) = 589;
    (I3[3] => CO[3]) = 417;
    (I3[3] => CO[4]) = 488;
    (I3[3] => CO[5]) = 439;
    (I3[3] => CO[6]) = 510;
    (I3[3] => CO[7]) = 443;
    (I3[4] => O[4]) = 292;
    (I3[4] => O[5]) = 366;
    (I3[4] => O[6]) = 457;
    (I3[4] => O[7]) = 530;
    (I3[4] => CO[4]) = 287;
    (I3[4] => CO[5]) = 380;
    (I3[4] => CO[6]) = 451;
    (I3[4] => CO[7]) = 410;
    (I3[5] => O[5]) = 292;
    (I3[5] => O[6]) = 462;
    (I3[5] => O[7]) = 535;
    (I3[5] => CO[5]) = 385;
    (I3[5] => CO[6]) = 456;
    (I3[5] => CO[7]) = 415;
    (I3[6] => O[6]) = 292;
    (I3[6] => O[7]) = 366;
    (I3[6] => CO[6]) = 287;
    (I3[6] => CO[7]) = 404;
    (I3[7] => O[7]) = 292;
    (I3[7] => CO[7]) = 409;
    (CI => O[0]) = 77;
    (CI => O[1]) = 150;
    (CI => O[2]) = FIRST ? 274 : 129;
    (CI => O[3]) = FIRST ? 347 : 202;
    (CI => O[4]) = FIRST ? 334 : 120;
    (CI => O[5]) = FIRST ? 407 : 193;
    (CI => O[6]) = FIRST ? 357 : 131;
    (CI => O[7]) = FIRST ? 430 : 204;
    (CI => CO[0]) = 71;
    (CI => CO[1]) = FIRST ? 197 : 52;
    (CI => CO[2]) = FIRST ? 268 : 123;
    (CI => CO[3]) = FIRST ? 257 : 43;
    (CI => CO[4]) = FIRST ? 328 : 114;
    (CI => CO[5]) = FIRST ? 280 : 54;
    (CI => CO[6]) = FIRST ? 351 : 125;
    (CI => CO[7]) = FIRST ? 79 : 41;
  endspecify
endmodule
