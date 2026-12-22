# Real-Time Audio DSP Engine on FPGA

I2S microphone -> Hann window -> 512-point fixed-point FFT -> async FIFO -> 640x480 HDMI spectrum,
on a Sipeed Tang Nano 20K (Gowin GW2AR-18). Work in progress.

## Day 1: prove the toolchain

### 1. Install (once)

```bash
brew install openfpgaloader icarus-verilog
python3 -m venv .venv && source .venv/bin/activate
python3 -m pip install "cocotb>=2.0" numpy matplotlib pyserial
```

Also install Gowin EDA (macOS DMG). On first launch: System Settings -> Privacy & Security -> Open Anyway.

### 2. Simulate

```bash
cd sim
make
```

You should see `led_walks_one_step_per_div PASS`. Waveforms land in `sim/sim_build/` (open the `.fst` in Surfer).

### 3. Build in Gowin EDA

1. File -> New -> FPGA Design Project. Device: **GW2AR-LV18QN88C8/I7**, version **C**.
2. Add `rtl/top.sv`, `constraints/tangnano20k.cst`, `constraints/timing.sdc`.
3. Project -> Configuration -> Synthesize: Verilog language = **SystemVerilog 2017**; top module = `top`.
4. Run Synthesize, then Place & Route. The bitstream is `impl/pnr/<project>.fs`.

### 4. Flash

```bash
openFPGALoader -b tangnano20k impl/pnr/<project>.fs      # to RAM: fast, lost at power-off
openFPGALoader -b tangnano20k -f impl/pnr/<project>.fs   # to flash: survives power-off
```

Done when one LED walks across the board about 4 times a second.

**If flashing fails:** plug straight into the Mac (no hub), then update the BL616 debugger firmware
(Sipeed wiki, "Update the debugger").

## Phase 1: video out (640x480 @ 60 Hz over HDMI)

New files: `rtl/top_video.sv`, `rtl/test_pattern.sv`, `rtl/hdmi/{video_timing,tmds_encoder,hdmi_tx}.sv`,
`constraints/video.cst`, `constraints/video.sdc`, and two new tests.

### 1. Simulate

```bash
cd sim
make            # runs all tests: blinky, tmds, timing
make TEST=tmds  # or just one
```

### 2. New Gowin project

1. File -> New -> FPGA Design Project, name `video`, location: this repo folder. Device **GW2AR-LV18QN88C8/I7**, version **C**.
2. Add Files: `rtl/top_video.sv`, `rtl/test_pattern.sv`, the three files in `rtl/hdmi/`, `constraints/video.cst`, `constraints/video.sdc`.
3. Project -> Configuration -> Synthesize: **System Verilog 2017**, top module **top_video**.

### 3. Generate the clocks (Tools -> IP Core Generator -> Hard Module -> CLOCK)

- **rPLL**: Module Name `Gowin_rPLL`, CLKIN **27** MHz, CLKOUT expected **126** MHz, tolerance 0,
  **Enable LOCK** checked. Click Calculate, then OK and add it to the project.
- **CLKDIV**: Module Name `Gowin_CLKDIV`, Division Factor **5**. OK and add it to the project.

If either generated module has different port names than `top_video.sv` expects, match them in `top_video.sv`.

### 4. Build, flash, look

Synthesize -> Place & Route -> `openFPGALoader -b tangnano20k video/impl/pnr/video.fs`, with HDMI plugged into the monitor.
LED0 lights when the PLL locks. Expect 8 color bars.
Then set `PATTERN = 1` at the top of `top_video.sv`, rebuild, and expect 64 green test bars.
