# cocotb + Icarus Verilog. Written for cocotb 2.x.
#
#   make                 run every test
#   make TEST=blinky     run one test (blinky, tmds, timing, butterfly, agu, fft, fifo, dsp, uart)
#
# Each test gets its own build folder: sim_build/<test>/ (waveforms land there too).

TESTS := blinky tmds timing butterfly agu fft fifo dsp uart

ifndef TEST

# No TEST given: run them all, one after another.
.PHONY: all
all:
	@for t in $(TESTS); do $(MAKE) --no-print-directory TEST=$$t || exit 1; done

else

SIM           ?= icarus
TOPLEVEL_LANG  = verilog
SIM_BUILD      = sim_build/$(TEST)
COMPILE_ARGS  += -g2012
WAVES          = 1

RTL = $(PWD)/../rtl

ifeq ($(TEST),blinky)
  VERILOG_SOURCES     = $(RTL)/top.sv
  COCOTB_TOPLEVEL     = top
  COCOTB_TEST_MODULES = test_top
  COMPILE_ARGS       += -Ptop.CLK_HZ=8 -Ptop.STEP_HZ=1
endif

ifeq ($(TEST),tmds)
  VERILOG_SOURCES     = $(RTL)/hdmi/tmds_encoder.sv
  COCOTB_TOPLEVEL     = tmds_encoder
  COCOTB_TEST_MODULES = test_tmds
endif

ifeq ($(TEST),timing)
  VERILOG_SOURCES     = $(RTL)/hdmi/video_timing.sv
  COCOTB_TOPLEVEL     = video_timing
  COCOTB_TEST_MODULES = test_timing
  # A tiny 16x8 "screen" so a full frame simulates fast (must match test_timing.py)
  COMPILE_ARGS       += -Pvideo_timing.H_ACTIVE=16 -Pvideo_timing.H_FRONT=2 \
                        -Pvideo_timing.H_SYNC=3 -Pvideo_timing.H_BACK=4 \
                        -Pvideo_timing.V_ACTIVE=8 -Pvideo_timing.V_FRONT=1 \
                        -Pvideo_timing.V_SYNC=2 -Pvideo_timing.V_BACK=3
endif

ifeq ($(TEST),butterfly)
  VERILOG_SOURCES     = $(RTL)/fft/butterfly.sv
  COCOTB_TOPLEVEL     = butterfly
  COCOTB_TEST_MODULES = test_butterfly
endif

ifeq ($(TEST),agu)
  VERILOG_SOURCES     = $(RTL)/fft/fft_agu.sv
  COCOTB_TOPLEVEL     = fft_agu
  COCOTB_TEST_MODULES = test_agu
endif

ifeq ($(TEST),fft)
  VERILOG_SOURCES     = $(RTL)/fft/butterfly.sv $(RTL)/fft/fft_agu.sv $(RTL)/fft/twiddle_rom.sv \
                        $(RTL)/fft/dp_ram.sv $(RTL)/fft/fft_core.sv
  COCOTB_TOPLEVEL     = fft_core
  COCOTB_TEST_MODULES = test_fft_core
endif

ifeq ($(TEST),fifo)
  VERILOG_SOURCES     = $(RTL)/spectrum/async_fifo.sv
  COCOTB_TOPLEVEL     = async_fifo
  COCOTB_TEST_MODULES = test_async_fifo
endif

ifeq ($(TEST),dsp)
  VERILOG_SOURCES     = $(RTL)/fft/butterfly.sv $(RTL)/fft/fft_agu.sv $(RTL)/fft/twiddle_rom.sv \
                        $(RTL)/fft/dp_ram.sv $(RTL)/fft/fft_core.sv \
                        $(RTL)/spectrum/sine_rom.sv $(RTL)/spectrum/hann_rom.sv $(RTL)/spectrum/dds.sv \
                        $(RTL)/spectrum/capture.sv $(RTL)/spectrum/window_loader.sv \
                        $(RTL)/spectrum/readout.sv $(RTL)/spectrum/dsp_core.sv
  COCOTB_TOPLEVEL     = dsp_core
  COCOTB_TEST_MODULES = test_dsp_core
  # A frame every 10,240 clocks instead of 327,680 so the test runs fast
  COMPILE_ARGS       += -Pdsp_core.SAMPLE_DIV=20
endif

ifeq ($(TEST),uart)
  VERILOG_SOURCES     = $(RTL)/stream/uart_rx.sv $(RTL)/stream/sample_assembler.sv $(RTL)/stream/uart_audio.sv
  COCOTB_TOPLEVEL     = uart_audio
  COCOTB_TEST_MODULES = test_uart_audio
  COMPILE_ARGS       += -Puart_audio.CLKS_PER_BIT=8
endif

include $(shell cocotb-config --makefiles)/Makefile.sim
.DEFAULT_GOAL := sim

endif
