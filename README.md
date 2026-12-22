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
