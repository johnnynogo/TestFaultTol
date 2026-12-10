read_netlist ../pdt2002.v -format verilog -insensitive -library
read_netlist ../b06_scan.v -format verilog -insensitive
run_build_model b06
set_drc ../b06_scan.spf
set_delay -launch_cycle system_clock
set_delay -nopi_changes
add_pi_constraints 0 test_se
run_drc
set_faults -model transition
set_faults -summary verbose
set_faults -fault_coverage
add_faults -all
set_atpg -capture_cycles 2
run_atpg -auto_compression
report_summaries
analyze_faults U30/I2 -slow r -verbose
write_faults b06_loc_af_faults.txt -all -uncollapsed -replace
write_patterns b06_loc_af.stil -format stil -replace
quit
