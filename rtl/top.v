`timescale 1ns / 1ps

module top(

    input clk,
    input rst,

    output hsync,
    output vsync,

    output [2:0] red,
    output [2:0] green,
    output [1:0] blue
);

// ======================================================
// 25 MHz CLOCK
// ======================================================

reg clk25 = 0;

always @(posedge clk)
begin
    clk25 <= ~clk25;
end

// ======================================================
// CONVOLUTION SIGNALS
// ======================================================

wire [13:0] in_addr;
wire [7:0]  in_pixel;

wire [13:0] out_addr;
wire [7:0]  out_pixel;

wire we;
wire done;

// ======================================================
// INPUT BRAM
// ======================================================

input_image input_bram (

    .clka(clk),
    .addra(in_addr),
    .douta(in_pixel)

);

// ======================================================
// OUTPUT BRAM
// ======================================================

wire [7:0] vga_pixel;
wire [13:0] vga_addr;

output_image output_bram (

    .clka(clk25),

    .wea(we),
    .addra(done ? vga_addr : out_addr),

    .dina(out_pixel),
    .douta(vga_pixel)

);

// ======================================================
// CONVOLUTION ENGINE
// ======================================================

convolution_engine conv (

    .clk(clk),
    .rst(rst),

    .in_addr(in_addr),
    .in_pixel(in_pixel),

    .out_addr(out_addr),
    .out_pixel(out_pixel),

    .we(we),
    .done(done)

);

// ======================================================
// VGA COUNTERS
// ======================================================

reg [9:0] h_count = 0;
reg [9:0] v_count = 0;

// ======================================================
// VGA TIMING
// ======================================================

parameter H_VISIBLE = 640;
parameter H_FRONT   = 16;
parameter H_SYNC    = 96;
parameter H_BACK    = 48;
parameter H_TOTAL   = 800;

parameter V_VISIBLE = 480;
parameter V_FRONT   = 10;
parameter V_SYNC    = 2;
parameter V_BACK    = 33;
parameter V_TOTAL   = 525;

// ======================================================
// VGA COUNTERS
// ======================================================

always @(posedge clk25 or posedge rst)
begin

    if(rst)
    begin
        h_count <= 0;
        v_count <= 0;
    end

    else
    begin

        if(h_count == H_TOTAL-1)
        begin

            h_count <= 0;

            if(v_count == V_TOTAL-1)
                v_count <= 0;
            else
                v_count <= v_count + 1;

        end

        else
            h_count <= h_count + 1;

    end

end

// ======================================================
// SYNC
// ======================================================

assign hsync =
~((h_count >= 656) && (h_count < 752));

assign vsync =
~((v_count >= 490) && (v_count < 492));

// ======================================================
// IMAGE POSITION
// ======================================================

parameter H_OFFSET = 256;
parameter V_OFFSET = 176;

// ======================================================
// IMAGE REGION
// ======================================================

wire image_on;

assign image_on =
(h_count >= H_OFFSET) &&
(h_count < H_OFFSET + 128) &&
(v_count >= V_OFFSET) &&
(v_count < V_OFFSET + 128);

// ======================================================
// VGA ADDRESS
// ======================================================

wire [6:0] img_x;
wire [6:0] img_y;

assign img_x = h_count - H_OFFSET;
assign img_y = v_count - V_OFFSET;

assign vga_addr = img_y * 128 + img_x;

// ======================================================
// RGB
// ======================================================

assign red =
(image_on && done) ? vga_pixel[7:5] : 0;

assign green =
(image_on && done) ? vga_pixel[7:5] : 0;

assign blue =
(image_on && done) ? vga_pixel[7:6] : 0;

endmodule