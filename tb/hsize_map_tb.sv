// Exhaustive check of the H-size -> retimer control mapping: every UI step
// (-8..+2).
`timescale 1ns/1ps

module hsize_map_tb;

reg signed [7:0] h_size = 0;
wire             enable;
wire signed [3:0] scale;

zaparoo_hsize_map dut (.h_size(h_size), .enable(enable), .scale(scale));

integer errors = 0;
integer s;
reg exp_en;
reg signed [3:0] exp_scale;

initial begin
	for (s = -8; s <= 2; s = s + 1) begin
		h_size = s[7:0];
		#1;
		exp_en = (s != 0);
		if (enable !== exp_en) begin
			errors = errors + 1;
			$display("FAIL: size %0d enable %b, expected %b", s, enable, exp_en);
		end
		if (exp_en) begin
			// hretime zero-skip: effective = scale + (scale >= 0 ? 1 : 0)
			exp_scale = (s < 0) ? s[3:0] : (s - 1);
			if (scale !== exp_scale) begin
				errors = errors + 1;
				$display("FAIL: size %0d scale %0d, expected %0d", s, scale, exp_scale);
			end
		end
	end
	if (errors == 0) $display("PASS: hsize map covers every UI step, unity off");
	else $fatal(1, "%0d hsize map check(s) failed", errors);
	$finish;
end

initial begin
	#100000; $fatal(1, "hsize map test timeout");
end

endmodule
