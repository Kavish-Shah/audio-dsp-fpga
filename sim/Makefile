# cocotb + Icarus Verilog. Run `make` in this folder.
# Written for cocotb 2.x (pip install "cocotb>=2.0").

SIM           ?= icarus
TOPLEVEL_LANG  = verilog

VERILOG_SOURCES = $(PWD)/../rtl/top.sv

# SystemVerilog mode, and a tiny divider so the test runs fast
COMPILE_ARGS += -g2012 -Ptop.CLK_HZ=8 -Ptop.STEP_HZ=1

COCOTB_TOPLEVEL     = top
COCOTB_TEST_MODULES = test_top

# Dump waveforms into sim_build/ (open the .fst file in Surfer)
WAVES = 1

include $(shell cocotb-config --makefiles)/Makefile.sim
