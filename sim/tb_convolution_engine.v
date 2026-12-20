`timescale 1ns / 1ps
////////////////////////////////////////////////////////////////////////////////
// Self-checking testbench for convolution_engine
//
// Models the two single-port BRAMs the engine talks to in top.v:
//   * input BRAM  - synchronous read (1-cycle latency, like the Xilinx
//                   Block Memory Generator core), initialised from
//                   input_image.hex (see coe_to_hex.py)
//   * output BRAM - synchronous write, dumped to rtl_output.hex at the end
//
// The dump is compared pixel-by-pixel against a Python golden model by
// compare_output.py, which also searches small spatial offsets so any
// pipeline misalignment between the filtered data and its write address
// is measured instead of guessed.
//
// Run (from the repository root):
//   python3 sim/coe_to_hex.py data/input_image_128x128.coe sim/input_image.hex
//   iverilog -o sim/tb.vvp rtl/convolution_engine.v sim/tb_convolution_engine.v
//   vvp sim/tb.vvp
//   python3 sim/compare_output.py
// The same testbench also runs in Xilinx ISim: add it as a simulation
// source, set it as the simulation top, and put input_image.hex in the
// simulator working directory.
////////////////////////////////////////////////////////////////////////////////

module tb_convolution_engine;

    localparam WIDTH  = 128;
    localparam HEIGHT = 128;
    localparam DEPTH  = WIDTH * HEIGHT;   // 16,384

    reg         clk;
    reg         rst;
    wire [13:0] in_addr;
    reg  [7:0]  in_pixel;
    wire [13:0] out_addr;
    wire [7:0]  out_pixel;
    wire        we;
    wire        done;

    // ------------------------------------------------------------------
    // BRAM models
    // ------------------------------------------------------------------
    reg [7:0] input_mem  [0:DEPTH-1];
    reg [7:0] output_mem [0:DEPTH-1];
    reg       written    [0:DEPTH-1];

    integer i;
    integer write_count;
    integer unique_writes;
    integer cycle_count;

    convolution_engine dut (
        .clk       (clk),
        .rst       (rst),
        .in_addr   (in_addr),
        .in_pixel  (in_pixel),
        .out_addr  (out_addr),
        .out_pixel (out_pixel),
        .we        (we),
        .done      (done)
    );

    // 50 MHz clock (20 ns period), matching the Spartan-3E board clock
    initial clk = 1'b0;
    always #10 clk = ~clk;

    // Input BRAM: synchronous read, data valid the cycle after the address
    always @(posedge clk)
        in_pixel <= input_mem[in_addr];

    // Output BRAM: synchronous write. Sampled on the falling edge so the
    // engine's registered outputs for this cycle are stable; this records
    // exactly the (address, data) pairs the engine presents with we = 1.
    always @(negedge clk) begin
        if (!rst && we) begin
            output_mem[out_addr] = out_pixel;
            write_count = write_count + 1;
            if (!written[out_addr]) begin
                written[out_addr] = 1'b1;
                unique_writes = unique_writes + 1;
            end
        end
    end

    initial begin
        $readmemh("sim/input_image.hex", input_mem);
        for (i = 0; i < DEPTH; i = i + 1) begin
            output_mem[i] = 8'h00;
            written[i]    = 1'b0;
        end
        write_count   = 0;
        unique_writes = 0;
        cycle_count   = 0;
        in_pixel      = 8'h00;

        rst = 1'b1;
        repeat (4) @(posedge clk);
        rst = 1'b0;

        // One pixel per clock: a full 128x128 pass is 16,384 cycles.
        // Allow generous margin, then fail loudly if done never comes.
        while (!done && cycle_count < 40000) begin
            @(posedge clk);
            cycle_count = cycle_count + 1;
        end
        repeat (4) @(posedge clk);   // let the last writes land

        if (!done) begin
            $display("FAIL: done never asserted after %0d cycles", cycle_count);
            $finish;
        end

        $writememh("sim/rtl_output.hex", output_mem);
        $display("done asserted after %0d cycles", cycle_count);
        $display("writes presented : %0d", write_count);
        $display("unique addresses : %0d of %0d", unique_writes, DEPTH);
        $display("output dumped to sim/rtl_output.hex");
        $finish;
    end

endmodule
