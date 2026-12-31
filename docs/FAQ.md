# Frequently asked questions

Short answers to the questions this design raises most often. The
[README](../README.md) and [`results.md`](../results.md) have the full detail.

## Why is the output slightly darker than a true 3×3 average?

The nine window pixels are summed, then scaled with `(sum * 28) >> 8` instead
of divided by 9. That is 28/256 ≈ 0.109 rather than 1/9 ≈ 0.111, so the result
reads about 1.6% below a true average. It is a deliberate trade: one multiply
and a shift, and no divider in hardware.

## Why is there an unwritten border around the filtered image?

A result is only written where a complete 3×3 neighbourhood has been streamed
in (`x >= 2 && y >= 2 && x < 126 && y < 126`). That writes 124 × 124 = 15,376
of the 16,384 output pixels; the outer border keeps the output BRAM's power-up
value. Border replication or zero-padding is listed as future work in the
README.

## Why does the filtered image land four columns to the right in simulation?

The self-checking testbench in [`sim/`](../sim/) measures a 4-cycle pipeline
lag — address register, BRAM read, `pixel_reg`, output register — that is not
matched in the write address. The arithmetic itself is exact
(14,880/14,880 pixels, zero error against the Python golden model); only the
placement is shifted, and rows stay aligned. Delaying the write
address/valid path by that lag is the fix noted in the README.

## What causes the vertical striping in the hardware photo?

The likely cause is the clock-domain hand-off: the output BRAM is clocked by
`clk25` while the convolution engine produces a pixel every `clk`, so
alternate writes can be missed. No timing constraints were set either. The
README's future-work list covers both: write in one clock domain (or use a
true dual-port BRAM) and add `PERIOD` constraints.

## How do I use my own image?

Resize it to 128×128, convert to 8-bit grayscale, and write the pixels
row-major as a decimal COE file — `memory_initialization_radix=10;` followed
by `memory_initialization_vector=` and 16,384 comma-separated values — then
regenerate the `input_image` BRAM in ISE. The step-by-step ISE flow is in the
README's "How to run it in Xilinx ISE" section.

## Can this do sharpening or edge detection instead of blur?

The structure generalises: the line buffers, sliding window and adder tree
stay the same, and a different kernel mainly means adding coefficients and
signed arithmetic. Sobel/Prewitt edge detection, sharpening and Gaussian
blur are all listed as future work; the committed design is the all-ones
3×3 average only.
