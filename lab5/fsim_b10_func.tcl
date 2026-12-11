set_messages -display
read_netlist ../pdt2002.v -format verilog -insensitive -library
read_netlist ../b10.v -format verilog -insensitive
run_build_model b10
run_drc ../b10.spf
set_patterns -external b10_func_bist.vcd -sensitive -strobe_period {100 ns} -strobe_offset {40 ns} -vcd_clock auto
run_simulation -sequential
set_faults -model stuck
set_faults -summary verbose
set_faults -fault_coverage
add_faults -all
run_fault_sim -sequential
report_summaries
report_faults -profile
write_faults b10_func_faults.txt -all -uncollapsed -replace
quit