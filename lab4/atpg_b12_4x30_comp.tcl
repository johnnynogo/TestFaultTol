read_netlist ../pdt2002.v -format verilog -insensitive -library
read_netlist b12_4x30.v -format verilog -insensitive
run_build_model b12
set_drc b12_4x30_scancompress.spf
run_drc
report_scan_chains
report_compressors -load -verbose
report_compressors -unload -verbose
report_nonscan_cells -summary
set_faults -model stuck
set_faults -summary verbose
set_faults -fault_coverage
add_faults -all
run_atpg -auto_compression
report_summaries
write_faults b12_4x30_comp_faults.txt -all -uncollapsed -replace
write_patterns b12_4x30_comp.stil -format stil -replace
quit
