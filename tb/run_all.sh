#!/usr/bin/env bash
# Simple runner — uses Icarus Verilog (iverilog + vvp).
# Install: brew install icarus-verilog
#
# Usage:
#   cd tb
#   ./run_all.sh           # run every testbench
#   ./run_all.sh control   # run a single testbench by short name

set -e
cd "$(dirname "$0")"

RTL="../l2_cache_pkg.sv ../add_split.sv ../input_arbiter.sv \
     ../Tag_Ram.sv ../data_ram.sv ../Comparator.sv \
     ../pipeline_register1.sv ../pipeline_register2.sv ../pipeline_register3.sv ../control.sv \
     ../mshr.sv ../main_memory.sv ../write_buffer.sv \
     ../cache_core.sv ../l2_cache_top.sv"

run_one () {
    local name=$1
    local tb_file=tb_${name}.sv
    local top=tb_${name}
    local out=build_${name}.vvp

    if [[ ! -f $tb_file ]]; then
        echo "skip: $tb_file not found"
        return
    fi
    echo "=============================================="
    echo "  $name"
    echo "=============================================="
    iverilog -g2012 -o "$out" -s "$top" $RTL "$tb_file"
    vvp "$out"
    rm -f "$out"
}

if [[ -n $1 ]]; then
    run_one "$1"
else
    for n in add_split input_arbiter tag_ram data_ram comparator \
             pipeline_register1 control \
             main_memory write_buffer mshr \
             cache_core l2_cache_top; do
        run_one "$n"
    done
fi
