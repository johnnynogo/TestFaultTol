# b10_scan_insertion.tcl - scan chain insertion on b10 with Design Compiler
# Run from ~/lab3:   ./dc.sh b10_scan_insertion.tcl
# Outputs (in run/): b10_scan.v (netlist with scan) and b10_scan.spf (STIL procedure file)

uplevel #0 source ../pdt2002.dc_setup.tcl        ;# library and dont_use cells

# ---------------------------------------------------------------- read the netlist
read_verilog ../b12.v
current_design b12
link                                              ;# resolve the cells in pdt2002.db
check_design

report_area                                       ;# area BEFORE scan insertion

# flip-flops to keep OUT of the scan chain (partial scan, Part D)

# ---------------------------------------------------------------- scan configuration
set test_default_scan_style multiplexed_flip_flop  ;# mux-scan flip-flops
set_dft_configuration -scan_compression enable
create_test_protocol -infer_asynch -infer_clock    ;# find the clock and the asynchronous reset
dft_drc                                            ;# test design rules BEFORE insertion
set_scan_configuration -chain_count 4              ;# number of scan chains
set_scan_compression_configuration -chain_count 30

# ---------------------------------------------------------------- scan insertion
preview_dft                                        ;# what insert_dft is going to do
insert_dft
dft_drc                                            ;# test design rules AFTER insertion
change_names -rules verilog -hierarchy

report_scan_path -view existing -chain all         ;# the chains: scan-in, scan-out, length
report_scan_path -view existing -cell all          ;# the cells of each chain, in order

report_area                                        ;# area AFTER scan insertion

# ---------------------------------------------------------------- outputs
write -hierarchy -format verilog -output b12_4x30.v
write_test_protocol -output b12_4x30_scan.spf -test_mode Internal_scan
write_test_protocol -output b12_4x30_scancompress.spf -test_mode ScanCompression_mode

quit
