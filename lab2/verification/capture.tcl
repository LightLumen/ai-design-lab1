set w [wvCreateWindow]
wvOpenFile -win $w 05-loop.fsdb
wvSetWindowTimeUnit -win $w 1 ns
wvAddSignal -win $w {/testbench/pipeline_0/clock} {/testbench/pipeline_0/pc[63:0]} {/testbench/pipeline_0/redirect} {/testbench/pipeline_0/d_valid} {/testbench/pipeline_0/x_valid} {/testbench/pipeline_0/committing}
wvSetRadix -win $w -Unsigned -format Dec {/testbench/pipeline_0/pc[63:0]}
wvRenameSignal -win $w {/testbench/pipeline_0/pc[63:0]} pc
wvSetPreference -win $w -signalType off -dispInOut off -dispVerilogVHDL off -dispNetReg off -busSize off -valueBeforeCursor off
wvDeselectAll -win $w
wvZoom -win $w 2598 2655
wvSetCursor -win $w 2632.5
wvRefresh -win $w
update
after 500
puts "branch: [wvCapture -win $w -file [file normalize branch.png]]"
set w [wvCreateWindow]
wvOpenFile -win $w 12-copy.fsdb
wvSetWindowTimeUnit -win $w 1 ns
wvAddSignal -win $w {/testbench/pipeline_0/data_cmd[1:0]} {/testbench/pipeline_0/mem2proc_response[3:0]} {/testbench/pipeline_0/memory_access/pending[3:0]} {/testbench/pipeline_0/mem2proc_tag[3:0]} {/testbench/pipeline_0/d_wait} {/testbench/pipeline_0/w_value[63:0]}
wvSetRadix -win $w -Unsigned -format Dec {/testbench/pipeline_0/data_cmd[1:0]}
wvRenameSignal -win $w {/testbench/pipeline_0/data_cmd[1:0]} data_cmd
wvSetRadix -win $w -Unsigned -format Dec {/testbench/pipeline_0/mem2proc_response[3:0]}
wvRenameSignal -win $w {/testbench/pipeline_0/mem2proc_response[3:0]} response
wvSetRadix -win $w -Unsigned -format Dec {/testbench/pipeline_0/memory_access/pending[3:0]}
wvRenameSignal -win $w {/testbench/pipeline_0/memory_access/pending[3:0]} pending
wvSetRadix -win $w -Unsigned -format Dec {/testbench/pipeline_0/mem2proc_tag[3:0]}
wvRenameSignal -win $w {/testbench/pipeline_0/mem2proc_tag[3:0]} return_tag
wvSetRadix -win $w -Unsigned -format Dec {/testbench/pipeline_0/w_value[63:0]}
wvRenameSignal -win $w {/testbench/pipeline_0/w_value[63:0]} w_value
wvSetPreference -win $w -signalType off -dispInOut off -dispVerilogVHDL off -dispNetReg off -busSize off -valueBeforeCursor off
wvDeselectAll -win $w
wvZoom -win $w 210 265
wvSetCursor -win $w 246
wvRefresh -win $w
update
after 500
puts "load: [wvCapture -win $w -file [file normalize load.png]]"
set w [wvCreateWindow]
wvOpenFile -win $w conv.fsdb
wvSetWindowTimeUnit -win $w 1 ns
wvAddSignal -win $w {/conv_accel_tb/c03/clk} {/conv_accel_tb/c03/busy} {/conv_accel_tb/c03/out_valid} {/conv_accel_tb/c03/out_ready} {/conv_accel_tb/c03/out_data[31:0]} {/conv_accel_tb/c03/done}
wvSetRadix -win $w -2Com -format Dec {/conv_accel_tb/c03/out_data[31:0]}
wvRenameSignal -win $w {/conv_accel_tb/c03/out_data[31:0]} out_data
wvSetPreference -win $w -signalType off -dispInOut off -dispVerilogVHDL off -dispNetReg off -busSize off -valueBeforeCursor off
wvDeselectAll -win $w
wvZoom -win $w 2376 2476
wvSetCursor -win $w 2455
wvRefresh -win $w
update
after 500
puts "done: [wvCapture -win $w -file [file normalize done.png]]"
set w [wvCreateWindow]
wvOpenFile -win $w conv.fsdb
wvSetWindowTimeUnit -win $w 1 ns
wvAddSignal -win $w {/conv_accel_tb/c03/clk} {/conv_accel_tb/c03/start} {/conv_accel_tb/c03/busy} {/conv_accel_tb/c03/out_valid} {/conv_accel_tb/c03/out_ready} {/conv_accel_tb/c03/out_data[31:0]}
wvSetRadix -win $w -2Com -format Dec {/conv_accel_tb/c03/out_data[31:0]}
wvRenameSignal -win $w {/conv_accel_tb/c03/out_data[31:0]} out_data
wvSetPreference -win $w -signalType off -dispInOut off -dispVerilogVHDL off -dispNetReg off -busSize off -valueBeforeCursor off
wvDeselectAll -win $w
wvZoom -win $w 1175 1268
wvSetCursor -win $w 1235
wvRefresh -win $w
update
after 500
puts "start: [wvCapture -win $w -file [file normalize start.png]]"
debExit
