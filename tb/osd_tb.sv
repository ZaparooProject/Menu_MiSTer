// Self-checking analog OSD test for every native mode, upright and rotated.
//
// The picture behind the OSD is black, so any non-black output is the OSD.
// The box is measured in video clocks and lines and checked for size and
// centering. The buffer alternates lit and dark columns, which become
// scanlines when rotated: 480i has to show both kinds across its two fields.
//
// Plusargs: +mode=0..4 (NTSC, 480i, PAL, NTSC wide, PAL wide), +rot=0..3
// (as sent by Main), +osd=<hex file> and +image=<ppm file> to look at a real
// menu. Without +mode it runs the whole matrix.
`timescale 1ns/1ps

module osd_tb;

reg clk = 0;
always #9.2593 clk = ~clk; // 54 MHz

integer mode, rot;
integer h_active, h_total, h_sync_start, h_sync_end, px_clocks, dot;
integer v_active, v_total;
reg interlaced;
integer errors = 0;
reg custom = 0; // +osd: not the alternating test rows

task set_mode(input integer m);
	begin
		mode = m;
		interlaced = (m == 1);
		case(m)
		1: begin h_active = 720; h_sync_start = 739; h_sync_end = 801; h_total = 858; px_clocks = 4; dot = 4; end
		2: begin h_active = 352; h_sync_start = 363; h_sync_end = 395; h_total = 432; px_clocks = 8; dot = 4; end
		3: begin h_active = 468; h_sync_start = 484; h_sync_end = 527; h_total = 572; px_clocks = 6; dot = 3; end
		4: begin h_active = 468; h_sync_start = 483; h_sync_end = 526; h_total = 576; px_clocks = 6; dot = 3; end
		default: begin h_active = 352; h_sync_start = 364; h_sync_end = 396; h_total = 429; px_clocks = 8; dot = 4; end
		endcase
		v_active = (m == 2 || m == 4) ? 288 : 240;
		v_total = v_active + 12; // the OSD only needs a gap; a short one saves time
	end
endtask

// Raster. 480i alternates 262 and 263 line fields.
integer hc = 0, vc = 230, frame = 0; // a short first frame
reg field = 0;
reg de = 0, hs = 0, vs = 0;
integer last_line;
always @(posedge clk) begin
	last_line = v_total - 1 + ((interlaced && field) ? 1 : 0);
	if(hc >= h_total * px_clocks - 1) begin
		hc <= 0;
		if(vc >= last_line) begin
			vc <= 0;
			frame <= frame + 1;
			field <= interlaced ? ~field : 1'b0;
		end
		else vc <= vc + 1;
	end
	else hc <= hc + 1;
	de <= (hc < h_active * px_clocks) && (vc < v_active);
	hs <= (hc >= h_sync_start * px_clocks) && (hc < h_sync_end * px_clocks);
	vs <= (vc >= v_active + 3) && (vc < v_active + 6);
end

// Commands, sent the way Main sends them.
reg io_osd = 0, io_strobe = 0;
reg [15:0] io_din = 0;
task word(input [15:0] value);
	begin
		@(posedge clk) io_din <= value;
		@(posedge clk) io_strobe <= 1;
		repeat(2) @(posedge clk);
		io_strobe <= 0;
		repeat(2) @(posedge clk);
	end
endtask

task enable_osd(input integer r);
	begin
		// Writing past line 8 selects the tall OSD; Main does this for the menu.
		@(posedge clk) io_osd <= 1;
		word(16'h0028);
		word(dut.osd_buffer[2048]);
		@(posedge clk) io_osd <= 0;
		repeat(4) @(posedge clk);
		io_osd <= 1;
		word(16'h0041);
		repeat(4) word(0);
		word(r);
		@(posedge clk) io_osd <= 0;
		repeat(4) @(posedge clk);
	end
endtask

wire [23:0] dout;
wire de_out, vs_out, hs_out;
osd
`ifdef OSD_PARAM
#(.FIXED_PIXSZ(4))
`endif
dut
(
	.clk_sys(clk), .io_osd(io_osd), .io_strobe(io_strobe), .io_din(io_din),
`ifndef OSD_PARAM
	.dot_clocks(dot[3:0]), .field(field),
`endif
	.clk_video(clk), .din(24'd0), .de_in(de), .vs_in(vs), .hs_in(hs),
	.dout(dout), .de_out(de_out), .vs_out(vs_out), .hs_out(hs_out), .osd_status()
);

// Measure one frame (one field of 480i) at a time.
integer x = 0, y = -1;
integer left, right, top, bottom, lit_lines, dark_lines;
integer lit;
reg in_osd, de_d = 0, vs_d = 0;
reg measuring = 0;
integer fd = 0;
reg [7:0] image [0:2399999];
always @(posedge clk) begin
	de_d <= de_out;
	vs_d <= vs_out;
	if(vs_out && !vs_d) begin
		y <= -1;
	end
	if(de_out) begin
		x <= de_d ? x + 1 : 0;
		if(!de_d) y <= y + 1;
		if(de_d && measuring) begin
			if(dout != 0) begin
				in_osd = 1;
				if(x + 1 < left) left = x + 1;
				if(x + 1 > right) right = x + 1;
				if(y < top) top = y;
				if(y > bottom) bottom = y;
				if(dout[23]) lit = lit + 1;
			end
			if(fd != 0 && ((x + 1) % dot) == dot / 2)
				image[(interlaced ? y * 2 + field_out : y) * 960 + (x + 1) / dot] = {dout[23], dout[21], 6'd0} | 8'h20;
		end
	end
	else if(de_d && measuring) begin
		if(in_osd) begin
			if(lit > 0) lit_lines = lit_lines + 1; else dark_lines = dark_lines + 1;
		end
		in_osd = 0;
		lit = 0;
	end
end
reg field_out = 0;
always @(posedge clk) if(vs_out) field_out <= ~field; // the field that follows

task measure;
	begin
		@(negedge vs_out);
		left = 1 << 20; right = -1; top = 1 << 20; bottom = -1;
		lit_lines = 0; dark_lines = 0; lit = 0; in_osd = 0;
		measuring = 1;
		@(posedge vs_out);
		measuring = 0;
	end
endtask

task check(input reg ok, input [8*40-1:0] what);
	if(!ok) begin
		errors = errors + 1;
		$display("FAIL mode %0d rot %0d: %0s", mode, rot, what);
	end
endtask

integer width, height, want_w, want_h, off_x, off_y, i, n;
integer lit0, dark0;
reg [8*256-1:0] name;
task run(input integer m, input integer r);
	begin
		set_mode(m);
		rot = r;
		enable_osd(r);
		repeat(3) @(posedge vs_out);
		measure();
		width = right - left + 1;
		height = bottom - top + 1;
		off_x = left - (h_active * px_clocks - right - 1);
		off_y = top - (v_active - bottom - 1);
		lit0 = lit_lines; dark0 = dark_lines;
		$display("mode %0d rot %0d: %0d clocks (%0d%% of width) x %0d lines (%0d%% of height), left %0d top %0d",
			m, r, width, 100 * width / (h_active * px_clocks), height, 100 * height / v_active, left, top);
		if(r[0]) begin
			// One OSD dot is a whole progressive pixel when rotated.
			want_w = 128 * dot * 2;
			want_h = (v_active > 256) ? 256 : 128;
			check(height == want_h, "rotated height");
		end
		else begin
			want_w = 256 * dot;
			check(height > 100 && height <= 160, "upright height");
		end
		check(width == want_w, "width");
		check(off_x > -40 && off_x < 40, "horizontal centering");
		check(off_y >= -8 && off_y <= 16, "vertical centering");
		if(m == 1) begin
			measure();
			if(r[0] && !custom) begin
				check(lit0 + lit_lines > 100 && dark0 + dark_lines > 100, "480i shows every row");
				check((lit0 == 0) != (lit_lines == 0), "480i fields show different rows");
			end
		end
	end
endtask

initial begin
	set_mode(0);
	for(i = 0; i < 5120; i = i + 1) dut.osd_buffer[i] = i[0] ? 8'hFF : 8'h00;
	if($value$plusargs("osd=%s", name)) begin
		custom = 1;
		$readmemh(name, dut.osd_buffer);
	end
	repeat(20) @(posedge clk);
	if($value$plusargs("mode=%d", mode)) begin
		if(!$value$plusargs("rot=%d", rot)) rot = 0;
		if($value$plusargs("image=%s", name)) begin
			for(i = 0; i < 2400000; i = i + 1) image[i] = 8'h20;
			fd = $fopen(name, "wb");
		end
		run(mode, rot);
		if(fd != 0) begin
			if(mode != 1) measure();
			n = v_active * (interlaced ? 2 : 1);
			$fwrite(fd, "P5\n%0d %0d\n255\n", h_active * px_clocks / dot, n);
			for(i = 0; i < n * 960; i = i + 1)
				if(i % 960 < h_active * px_clocks / dot) $fwrite(fd, "%c", image[i]);
			$fclose(fd);
		end
	end
	else begin
		for(n = 0; n < 5; n = n + 1) begin
			run(n, 0); run(n, 1);
		end
		run(1, 3);
	end
	if(errors != 0) begin $display("%0d errors", errors); $fatal(1); end
	$display("PASS osd_tb");
	$finish;
end

endmodule
