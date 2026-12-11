set_messages -display
read_netlist ../pdt2002.v -format verilog -insensitive -library
read_netlist ../b10_scan.v -format verilog -insensitive
run_build_model b10
set_drc ../b10_scan.spf
run_drc
set_patterns -external b10_scan_bist.vcd -sensitive -strobe_period {100 ns} -strobe_offset {40 ns} -vcd_clock auto
run_simulation -sequential
set_faults -model transition
set_faults -summary verbose
set_faults -fault_coverage
add_faults -all
run_fault_sim -sequential
report_summaries
write_faults b10_scan_tdf_faults.txt -all -uncollapsed -replace
quit