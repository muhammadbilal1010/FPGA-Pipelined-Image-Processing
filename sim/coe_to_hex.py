#!/usr/bin/env python3
"""Convert a Xilinx .coe memory-initialisation file to $readmemh hex.

Usage:
    python3 sim/coe_to_hex.py data/input_image_128x128.coe sim/input_image.hex
"""
import re
import sys


def read_coe(path):
    text = open(path).read()
    radix_match = re.search(r"memory_initialization_radix\s*=\s*(\d+)", text)
    radix = int(radix_match.group(1)) if radix_match else 10
    vector = text.split("memory_initialization_vector=", 1)[1]
    values = [int(tok, radix) for tok in re.findall(r"[0-9a-fA-F]+", vector)]
    return values


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    values = read_coe(sys.argv[1])
    if len(values) != 128 * 128:
        sys.exit(f"expected 16384 values, found {len(values)}")
    if not all(0 <= v <= 255 for v in values):
        sys.exit("values out of 8-bit range")
    with open(sys.argv[2], "w") as fh:
        fh.write("\n".join(f"{v:02x}" for v in values) + "\n")
    print(f"wrote {len(values)} values to {sys.argv[2]}")


if __name__ == "__main__":
    main()
