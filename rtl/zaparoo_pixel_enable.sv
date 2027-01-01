`timescale 1ns/1ps
// Keep the exported pixel enable idle while reset is held or the video PLL
// is unlocked. Restart the divider phase when video becomes available.
module zaparoo_pixel_enable (
    input wire clk,
    input wire reset,
    input wire [1:0] mode,
    input wire wide,
    output reg ce_pix
);
    // 54 MHz master: /8 = 6.75 MHz progressive, /6 = 9 MHz wide progressive,
    // /4 = 13.5 MHz 480i.
    reg [2:0] ce_div;
    reg [2:0] wide_div;
    always @(posedge clk) begin
        if (reset) begin
            ce_div <= 3'd0;
            wide_div <= 3'd0;
            ce_pix <= 1'b0;
        end
        else begin
            ce_div <= ce_div + 3'd1;
            wide_div <= (wide_div == 3'd5) ? 3'd0 : wide_div + 3'd1;
            ce_pix <= (mode == 2'd1) ? (ce_div[1:0] == 2'd0) :
                      wide ? (wide_div == 3'd0) : (ce_div == 3'd0);
        end
    end
endmodule
