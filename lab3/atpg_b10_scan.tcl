read_netlist ../pdt2002.v -format verilog -insensitive -library
read_netlist b10_scan.v -format verilog -insensitive
run_build_model b10
set_drc b10_scan.spf

run_drc
report_scan_chains
report_nonscan_cells -summary
set_faults -model stuck
set_faults -summary verbose
set_faults -fault_coverage
add_faults -all
run_atpg -auto_compression
report_summaries
write_faults b10_scan_faults.txt -all -uncollapsed -replace
write_patterns b10_scan.stil -format stil -replace
quit
