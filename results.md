# Results and verification notes

Every number here is copied from the project report or from the Xilinx reports committed in [`reports/`](reports/), and labelled with its source. Nothing was re-run for this repository, and where two sources disagree they are kept apart rather than averaged.

## Device utilisation — report screenshot

Source: Device Utilization Summary in the project report ([`images/device_utilization_summary.png`](images/device_utilization_summary.png)), the implemented design on `xc3s500e-4-fg320`.

| Resource | Used | Available | Utilisation |
| --- | ---: | ---: | ---: |
| Slice flip-flops | 148 | 9,312 | 1% |
| 4-input LUTs | 352 | 9,312 | 3% |
| Occupied slices | 247 | 4,656 | 5% |
| Slices with only related logic | 247 | 247 | 100% |
| Slices with unrelated logic | 0 | 247 | 0% |
| Total 4-input LUTs | 384 | 9,312 | 4% |
| LUTs used as logic | 224 | | |
| LUTs used as route-thru | 32 | | |
| LUTs used for 32×1 RAMs | 128 | | |
| Bonded IOBs | 12 | 232 | 5% |
| RAMB16s | 11 | 20 | 55% |
| BUFGMUXs | 2 | 24 | 8% |
| MULT18X18SIOs | 1 | 20 | 5% |
| Average fanout of non-clock nets | 4.30 | | |

## Device utilisation — XST synthesis estimate

Source: [`reports/synthesis_report.txt`](reports/synthesis_report.txt), Release 14.5, target `xc3s500e-4-fg320`. Synthesis estimates differ from the implemented numbers above because mapping and packing had not happened yet; the report screenshot is the headline.

| Resource | Used | Available | Utilisation |
| --- | ---: | ---: | ---: |
| Slices | 208 | 4,656 | 4% |
| Slice flip-flops | 153 | 9,312 | 1% |
| 4-input LUTs | 380 | 9,312 | 4% |
| LUTs used as logic | 252 | | |
| LUTs used as RAMs | 128 | | |
| IOs / bonded IOBs | 12 | 232 | 5% |
| BRAMs | 16 | 20 | 80% |
| MULT18X18SIOs | 1 | 20 | 5% |
| GCLKs | 2 | 24 | 8% |

## Timing

- **No timing constraints were set.** The Trace report ([`reports/timing_report.txt`](reports/timing_report.txt)) says so directly: `INFO:Timing:2698 - No timing constraints found, doing default enumeration.` So there is no "timing met" claim to make.
- XST synthesis estimate: minimum period **24.767 ns**, maximum frequency **40.376 MHz** for `clk`; minimum input arrival time before clock 4.653 ns; maximum output required time after clock 9.313 ns.
- Trace after place-and-route: clock-to-setup on `clk` **23.670 ns** (rise to rise); `rst` setup to `clk` 5.534 ns; clock-to-pad for the RGB outputs between 13.873 ns and 15.525 ns.

Read plainly: the estimated ceiling for the processing clock is around 40 MHz, below a 50 MHz board clock. The design still produced a recognisable image on hardware, but it was not timing-closed, and that is a plausible contributor to the artefacts below.

## Functional result

| Stage | How it was verified (report) |
| --- | --- |
| VGA timing and sync | Plain white screen on the monitor |
| BRAM initialisation and addressing | Stored image read from BRAM and displayed |
| Convolution | Engine and kernel integrated; processed image displayed |

No simulation testbench was in the submitted project, and no latency, throughput or power measurement was reported. The one-pixel-per-clock, 16,384-cycle frame pass quoted in the README is calculated from the RTL, not measured.

## Known discrepancies and artefacts

1. **Two different test images.** `data/input_image_128x128.coe` in the project files holds a 128×128 grayscale photograph of a puppy (16,384 decimal values, range 7–255), and the generated BRAM initialisation matches it. The report's input/output photographs show a different image. Both are shown in the README, labelled, rather than pretending they are the same run.
2. **Vertical striping in the output photo.** The convolution engine runs on `clk` and can assert `we` on consecutive `clk` cycles, but the output BRAM is clocked by `clk25 = clk / 2`. A single-port RAM sampled at half the producer rate can miss alternate writes, which matches the striped columns in the photograph. A dual-port output BRAM, or writing and reading in one domain, is the fix.
3. **Unwritten border.** Writes are gated to `2 <= x < 126` and `2 <= y < 126`, so 124×124 = 15,376 of 16,384 pixels are written and the border keeps its power-up value.
4. **Approximate average.** `(sum * 28) >> 8` is `sum × 0.109375` against a true `sum / 9 = sum × 0.111…`, about 1.6% dark, plus truncation from the shift.
5. **Tool versions.** The ISE project file records ISE 14.7, while the synthesis, place-and-route and Trace reports are Release 14.5. Both are stated as found.
6. **Window alignment.** Because the address, `pixel_reg`, window shift and output register are all updated in the same clocked block with non-blocking assignments, the sum written in a given cycle is the window assembled in previous cycles. The output address is computed from the current counters, so a small fixed spatial offset between the filtered data and its address is possible; it was not measured.

## What is not in this repository

- The full lab report PDF: its title page and document metadata carry university registration details. The report's own block diagram, top-level symbol, utilisation screenshot and input/output images are included.
- Generated ISE artefacts: bitstream, `.ngc`/`.ncd`/`.ngd` netlists and databases, PlanAhead runs, caches, logs, `_xmsgs`, and the two copies of the Xilinx Block Memory Generator product guide (about 7 MB each).
- Local machine paths: the COE path inside `ip_cores/input_image.xco` was changed to a relative path, and absolute paths were removed from the committed reports.
