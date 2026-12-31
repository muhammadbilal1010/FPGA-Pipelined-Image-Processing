# FPGA Pipelined Image Processing — 3×3 Convolution with BRAM and VGA Output

A hardware image-processing system in **Verilog** for the **Xilinx Spartan-3E (`xc3s500e-4-fg320`)**, built in **Xilinx ISE**. A 128×128, 8-bit grayscale image stored in Block RAM is streamed through a 3×3 convolution engine — line buffers, a sliding-window register array and a combinational adder tree — written into a second Block RAM, and displayed on a VGA monitor at 640×480 @ 60 Hz.

Digital System Design project by **Muhammad Bilal**, Computer Engineering, COMSATS University Islamabad.

📄 **Full project report:** [FPGA_Pipelined_Image_Processing_Report.pdf](docs/FPGA_Pipelined_Image_Processing_Report.pdf)

![System block diagram](images/system_block_diagram.png)

*System block diagram from the project report: Input BRAM → Convolution Engine → Output BRAM → VGA Controller → Display, with 8-bit pixels and 14-bit addresses (2¹⁴ = 16,384 = 128 × 128).*

## At a glance

| Item | Value (from the report and source code) |
| --- | --- |
| FPGA | Xilinx Spartan-3E `xc3s500e`, package `fg320`, speed grade `-4` |
| Tools | Xilinx ISE (project file ISE 14.7; synthesis / place-and-route reports Release 14.5), CORE Generator Block Memory Generator v7.3 |
| Language | Verilog RTL, generated VHDL wrappers for the BRAM IP cores |
| Image | 128 × 128 grayscale, 8 bits/pixel, 16,384 pixels |
| Filter | 3×3 average (box blur), all-ones kernel |
| Scaling | `out_pixel = (sum × 28) >> 8` — shift-and-scale approximation of ÷9, no divider |
| Memory | Two single-port BRAMs, 16,384 × 8 bit each; input preloaded from a `.coe` file |
| Streaming | Two 128-byte line buffers + 3×3 sliding-window registers; one new pixel accepted per clock |
| Display | VGA 640×480 @ 60 Hz (800×525 total), image drawn at offset (256, 176), RGB 3-3-2 |
| Clocks | Board clock `clk` for processing; `clk25 = clk / 2`, the ≈25 MHz VGA pixel clock |
| Utilisation | 247 occupied slices (5%), 148 slice flip-flops (1%), 11 RAMB16s (55%), 1 MULT18X18SIO (5%) |

## Why an FPGA?

Software image processing on a CPU is flexible, but a 3×3 neighbourhood operation re-reads every pixel up to nine times and processes pixels largely one after another. In hardware the same operation becomes a streaming datapath: each pixel is read from memory **once**, line buffers keep the two previous rows on chip, all nine window registers shift together, and the nine-input sum is computed combinationally in the same cycle the next pixel arrives. That is the parallelism this project demonstrates — no full frame buffer in the processing path, no divider, and a fixed one-pixel-per-clock scan.

## Architecture

Four blocks, exactly as in the report:

1. **Input BRAM** (`input_image`) — a CORE Generator Block Memory Generator v7.3 single-port RAM, 16,384 × 8 bit, initialised at configuration time from [`data/input_image_128x128.coe`](data/input_image_128x128.coe) (decimal radix, 16,384 values, row-major order).
2. **Convolution Engine** ([`rtl/convolution_engine.v`](rtl/convolution_engine.v)) — counter-based raster scan, BRAM-latency pipeline register, two line buffers, 3×3 sliding window, adder tree and shift-and-scale output.
3. **Output BRAM** (`output_image`) — an identical 16,384 × 8 bit single-port RAM with no initialisation file. It is the frame buffer for the filtered image: the convolution engine writes it while `done` is low, then the address port is handed to the VGA controller (`done ? vga_addr : out_addr`).
4. **VGA Controller** (in [`rtl/top.v`](rtl/top.v)) — horizontal/vertical counters, HSYNC/VSYNC generation, image-window decode and 8-bit grayscale to 3-3-2 RGB mapping.

![Top-level symbol](images/top_module_symbol.png)

*Top-level symbol from the report: `clk` and `rst` in; `hsync`, `vsync`, `red[2:0]`, `green[2:0]`, `blue[1:0]` out — 12 bonded IOBs in total.*

### Modules

| File | Module | Role |
| --- | --- | --- |
| `rtl/top.v` | `top` | Clock divider, BRAM and engine instantiation, VGA timing, sync, image placement, RGB output |
| `rtl/convolution_engine.v` | `convolution_engine` | Raster counters, line buffers, sliding window, 3×3 average, write-enable and `done` |
| `ip_cores/input_image.xco` / `.vhd` | `input_image` | Input BRAM configuration and generated wrapper (16,384×8, COE-initialised) |
| `ip_cores/output_image.xco` / `.vhd` | `output_image` | Output BRAM configuration and generated wrapper (16,384×8, uninitialised) |
| `constraints/spartan3e_vga.ucf` | — | Pin constraints: clock `B8`, reset `G18`, HSYNC `T4`, VSYNC `U3`, RGB pins |
| `data/input_image_128x128.coe` | — | 128×128 grayscale test image, decimal, row-major |

## The streaming / pipelined datapath

Control is deliberately simple: there is no FSM. Two 7-bit counters, `x` and `y`, scan the image in raster order, and a `done` flag ends the pass and switches the output BRAM over to display. Within that scan, data moves through registered stages so a new pixel can enter every clock:

**Stage 1 — Address and BRAM read.** `in_addr <= (y << 7) + x`. Because the width is 128 = 2⁷, the row multiply is a shift, not a multiplier.

**Stage 2 — BRAM-latency register.** Block RAM read data arrives a cycle after the address, so the returning pixel is captured in `pixel_reg`. The report calls this out explicitly: without it, the window and the line buffers would be misaligned with the memory output.

**Stage 3 — Line buffers.** `line0` and `line1` are 128 × 8-bit arrays holding the previous two rows. Each cycle `line1[x] <= line0[x]` and `line0[x] <= pixel_reg`, turning a one-dimensional BRAM stream into the three rows a 3×3 kernel needs. XST maps these to distributed RAM — 128 of the 4-input LUTs are reported as 32×1 RAMs.

**Stage 4 — Sliding window.** Nine registers shift left together and a new right-hand column is inserted:

```text
w00 w01 w02      w02 <= line1[x]     (row y-2)
w10 w11 w12      w12 <= line0[x]     (row y-1)
w20 w21 w22      w22 <= pixel_reg    (current row)
```

**Stage 5 — Combinational sum and scaling.** A 12-bit wire adds all nine registers (maximum 9 × 255 = 2,295, which needs 12 bits). Division by 9 is replaced by a multiply and shift:

```verilog
out_pixel <= (sum * 28) >> 8;   // 28/256 = 0.109375  ≈  1/9 = 0.111...
```

This uses the design's single MULT18X18SIO and reads about 1.6% below a true average — a deliberate hardware trade of a small, fixed brightness error for no divider.

**Stage 6 — Registered write-back.** `out_pixel`, `out_addr <= ((y-1) << 7) + (x-1)` and `we` are registered together, so the output BRAM sees a clean, aligned write.

### Valid region and borders

A result is written only where a complete neighbourhood has been streamed in:

```verilog
if (x >= 2 && y >= 2 && x < 126 && y < 126)
```

That is 124 × 124 = 15,376 written pixels out of 16,384; the outer border of the output BRAM is never written and displays as its power-up value. Border replication or zero-padding is listed under future work.

### Throughput (calculated from the code, not measured)

The scan visits all 16,384 positions at one position per `clk` cycle, accepting one input pixel per clock once the window is filled. At a 50 MHz board clock that is a full-frame pass in about 0.33 ms — far faster than the 16.7 ms VGA frame — after which `done` stays high and the same processed frame is displayed continuously. No throughput or latency was measured on hardware in the report, so treat this as arithmetic from the RTL, not a benchmark.

## VGA controller

640×480 @ 60 Hz needs more than the visible 640×480: front porch, sync and back porch make the real raster 800×525, and 800 × 525 × 60 = 25.2 MHz ≈ the 25 MHz pixel clock the report derives. `clk25` is generated by toggling a register on `clk`.

| Region | Horizontal (pixels) | Vertical (lines) |
| --- | --- | --- |
| Visible | 0–639 (640) | 0–479 (480) |
| Front porch | 640–655 (16) | 480–489 (10) |
| Sync | 656–751 (96) | 490–491 (2) |
| Back porch | 752–799 (48) | 492–524 (33) |
| **Total** | **800** | **525** |

Sync pulses are active-low, decoded directly from the counters. The 128×128 image is placed at `H_OFFSET = 256`, `V_OFFSET = 176` — centred horizontally ((640−128)/2 = 256) and vertically ((480−128)/2 = 176). Inside that window, and only once processing is `done`, the 8-bit gray value is mapped onto the board's 3-3-2 VGA DAC: `red = green = pixel[7:5]`, `blue = pixel[7:6]`. Everywhere else the output is black.

## Results

### Device utilisation

![Device utilization summary](images/device_utilization_summary.png)

*Device Utilization Summary screenshot from the project report.*

| Resource | Used | Available | Utilisation |
| --- | ---: | ---: | ---: |
| Slice flip-flops | 148 | 9,312 | 1% |
| 4-input LUTs | 352 | 9,312 | 3% |
| Occupied slices | 247 | 4,656 | 5% |
| Total 4-input LUTs | 384 | 9,312 | 4% |
| — used as logic | 224 | | |
| — used as route-thru | 32 | | |
| — used for 32×1 RAMs (line buffers) | 128 | | |
| Bonded IOBs | 12 | 232 | 5% |
| RAMB16s | 11 | 20 | 55% |
| BUFGMUXs | 2 | 24 | 8% |
| MULT18X18SIOs | 1 | 20 | 5% |
| Average fanout of non-clock nets | 4.30 | | |

The design is memory-bound, not logic-bound: 5% of slices but 55% of the block RAM, because two 128-Kbit frame stores dominate a Spartan-3E 500. Full numbers, the separate XST synthesis estimate and the timing reports are in [`results.md`](results.md).

### Images

The `.coe` file committed here holds this 128×128 grayscale test image (rendered directly from the COE data in this repository):

![COE test image](images/coe_test_image_128x128.png)

The report's hardware demonstration used a different test image. Input, and the processed frame photographed on the VGA monitor:

| Report input image | Report VGA output |
| --- | --- |
| ![Report input image](images/report_input_image.png) | ![Report VGA output](images/report_vga_output.png) |

Being straight about that screenshot: the subject and the text are recognisable and softened, which shows the BRAM → convolution → BRAM → VGA chain working end to end on hardware, but there is clear vertical striping. The likely causes are visible in the code and reports, and are analysed in [`results.md`](results.md) — chiefly that the output BRAM is clocked by `clk25` while the convolution engine produces a pixel every `clk`, so alternate writes can be missed, and that no timing constraints were set (XST estimated a 40.376 MHz maximum for `clk`). Fixing the clock-domain hand-off is the first item of future work.

### How it was brought up

The report's critical analysis describes stepwise debugging, each stage verified on the monitor before the next was added:

1. A plain white screen from the VGA controller, proving timing and sync.
2. An image read from BRAM and displayed, proving memory initialisation and addressing.
3. The convolution engine and kernel integrated, producing the processed output.

No simulation testbench was part of the submitted project; verification then was on hardware, stage by stage.

### Simulation verification (added after submission)

A self-checking testbench in [`sim/`](sim/) was added later, running the committed `rtl/convolution_engine.v` unmodified against a Python golden model of the same 3×3 average, including the `(sum * 28) >> 8` approximation. The input BRAM is modelled with its real one-cycle synchronous-read latency, initialised from this repository's own COE file.

- `done` after exactly **16,384 cycles** — one 128×128 pass, confirming one pixel per clock by measurement
- **15,376 writes to 15,376 unique addresses**, no address written twice
- Convolution arithmetic **100.00% exact: 14,880/14,880 pixels, zero error** — at a measured **4-column rightward offset**. The 4-cycle pipeline lag (address register, BRAM read, `pixel_reg`, output register) is not matched in the write address, so the filtered image lands four columns right of its address; rows are perfectly aligned. This is separate from the hardware striping above.

![Input, golden model and RTL output](sim/verification_triptych.png)

*Input | Python golden model | RTL output (red = unwritten border). Full run output in [`sim/verification_summary.txt`](sim/verification_summary.txt); analysis in [`results.md`](results.md).*

## How to run it in Xilinx ISE

1. Create a new ISE project for **Spartan3E / xc3s500e / fg320 / -4**, top-level source type HDL.
2. Add `rtl/top.v`, `rtl/convolution_engine.v` and `constraints/spartan3e_vga.ucf`. Set `top` as the top module.
3. Regenerate the two BRAMs from `ip_cores/input_image.xco` and `ip_cores/output_image.xco` (Block Memory Generator v7.3, single-port RAM, 16,384 × 8, native interface, always enabled). For `input_image`, point the initialisation file at `data/input_image_128x128.coe` if ISE does not resolve the relative path on your machine. The generated `.vhd` wrappers are included for reference; regenerating is the reliable route.
4. Synthesise, implement and generate the bitstream, then program the board over JTAG (iMPACT).
5. Connect a VGA monitor, apply `rst`, and the filtered 128×128 image appears centred on a black 640×480 screen.

To use your own image: resize to 128×128, convert to 8-bit grayscale, and write the pixels row-major as a decimal COE — `memory_initialization_radix=10;` followed by `memory_initialization_vector=` and 16,384 comma-separated values — then regenerate `input_image`.

Pin locations in the UCF are the ones used for this board; check them against your own board's manual before programming different hardware.

## Repository structure

```text
.
├── rtl/
│   ├── top.v                        # Clock divider, integration, VGA controller
│   └── convolution_engine.v         # Line buffers, sliding window, 3x3 average
├── ip_cores/
│   ├── input_image.xco / .vhd       # Input BRAM, 16384x8, COE-initialised
│   └── output_image.xco / .vhd      # Output BRAM, 16384x8
├── constraints/
│   └── spartan3e_vga.ucf            # Clock, reset, HSYNC/VSYNC, RGB pins
├── data/
│   └── input_image_128x128.coe      # 128x128 grayscale test image
├── images/                          # Report diagrams, utilisation, input/output
├── reports/
│   ├── synthesis_report.txt         # XST report (local paths removed)
│   └── timing_report.txt            # Trace report after place-and-route
├── results.md                       # Utilisation, timing, discrepancies, analysis
└── README.md
```

Generated ISE output — bitstream, netlists, place-and-route databases, caches, logs and the Xilinx IP documentation PDFs — is intentionally not committed; everything needed to rebuild is here, and [`.gitignore`](.gitignore) keeps those artefacts out.

## Limitations and future work

- **Clock-domain hand-off:** process and write the output BRAM in one clock domain, or use a true dual-port BRAM (write on `clk`, read on `clk25`), to remove the striping in the output photo.
- **Timing constraints:** add `PERIOD` constraints for `clk` and `clk25` and close timing properly; use a DCM instead of a toggling register for the pixel clock.
- **Borders:** replicate or zero-pad edges so all 128×128 output pixels are written.
- **Selectable kernels:** the window and adder tree generalise directly to sharpen, Sobel/Prewitt edge detection and Gaussian blur by adding coefficients and signed arithmetic.
- **Exact scaling:** a closer ÷9 constant, or a 3×3 kernel normalised by 8 or 16, removes the ≈1.6% brightness offset.
- **Larger and colour images:** 128×128 grayscale is set by on-chip BRAM; external SDRAM or a streaming camera input would lift both limits, and three channels would triple the line buffers.
- **Address alignment:** delay the write address/valid path by the measured 4-cycle pipeline lag (see Simulation verification), or subtract the lag and flush the scan so the rightmost centres are written. The testbench in `sim/` already checks this pixel by pixel.

## FAQ

Common questions — the ~1.6% brightness offset, the unwritten border, the
4-column simulation offset, the hardware striping, using your own image, and
other kernels — are answered in [`docs/FAQ.md`](docs/FAQ.md).

## Author

**Muhammad Bilal** — Computer Engineering, COMSATS University Islamabad. Digital System Design lab project, May 2026. The full project report is included at [docs/FPGA_Pipelined_Image_Processing_Report.pdf](docs/FPGA_Pipelined_Image_Processing_Report.pdf), and all figures in this README are from that report.
