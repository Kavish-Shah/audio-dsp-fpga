# Real-Time FPGA Audio Spectrum Analyzer

A real-time audio spectrum analyzer built entirely in FPGA logic, with no processor. Audio streams from a laptop over USB (or comes from an on-chip test tone), a hardware 512-point FFT finds which frequencies are present, and the spectrum is drawn live on an HDMI monitor, 82 times a second.

Built on a Sipeed Tang Nano 20K (Gowin GW2AR-18) in SystemVerilog, verified bit-exact against a Python golden model with cocotb.

Demo: https://github.com/user-attachments/assets/f6aeb5e7-c120-459f-a880-fcbedde7c438



## What it does

- **Live spectrum of streamed audio.** A Python script streams any song from a Mac to the FPGA over the board's USB serial link at 1 Mbaud; 64 bars (82 Hz – 5.3 kHz) dance to the music on a 640×480 HDMI display.
- **Hardware FFT.** A 512-point, radix-2, fixed-point FFT computes each frame in 6,912 clocks (0.26 ms), using only 4 hardware multipliers.
- **Two clock domains, one safe crossing.** Audio processing runs at 27 MHz and video at 25.2 MHz; results cross between them through a Gray-code asynchronous FIFO.
- **Built-in test signal.** With no audio streaming, an on-chip tone generator takes over; the board's buttons step its pitch one FFT bin at a time, and the spike on screen follows.

## Architecture

```mermaid
flowchart LR
    subgraph SYS["27 MHz domain (crystal)"]
        direction LR
        MAC["Mac: stream_audio.py"] -->|"USB serial, 1 Mbaud"| UART["UART RX +<br/>sample framing"]
        DDS["Test-tone<br/>generator"] --> MUX{"source<br/>select"}
        UART --> MUX
        MUX --> CAP["Ping-pong<br/>capture buffer"]
        CAP --> WIN["Hann window"]
        WIN --> FFT["512-pt FFT core<br/>(1 butterfly, in-place BRAM)"]
        FFT --> RD["|X|² → log2 →<br/>bar heights"]
        CTRL["Frame controller"] -.-> WIN & FFT & RD
    end
    RD --> FIFO["Async FIFO<br/>(Gray-code pointers,<br/>2-FF synchronizers)"]
    subgraph PIX["25.2 MHz domain (PLL)"]
        direction LR
        DISP["Bar renderer"] --> TMDS["TMDS encoders +<br/>10:1 serializers"] --> HDMI["HDMI monitor"]
        VT["640×480 timing"] --> DISP
    end
    FIFO --> DISP
```

| Clock | Frequency | Source | Drives |
| --- | --- | --- | --- |
| `clk_sys` | 27 MHz | Onboard crystal | UART, tone generator, capture, window, FFT, bar heights, FIFO write side |
| `clk_pix` | 25.2 MHz | PLL (27 × 14 / 3 = 126 MHz) ÷ 5 | Video timing, bar renderer, FIFO read side |
| `clk_ser` | 126 MHz | PLL | TMDS 10:1 serializers |

## How it works

**Framing.** Samples arrive at 42,187.5 per second (27 MHz / 640). A ping-pong buffer collects 512 of them (12.1 ms) into one half while the previous frame, in the other half, is processed. A frame controller (a four-state FSM) then runs three jobs back to back: window, FFT, readout. That takes about 7,500 clocks of the 327,680 available per frame, so the processing side is idle 98% of the time and never falls behind.

**Window.** Each sample is multiplied by a Hann window coefficient on its way into the FFT, which tapers the frame edges and stops a tone from smearing into neighboring bins (spectral leakage).

**FFT core.** Radix-2 decimation-in-time, computed in place in one dual-port block RAM. Samples are loaded in bit-reversed order, so results come out in natural order. An address generator walks all 9 stages × 256 butterflies by inserting a 0 bit into the butterfly counter at the stage position. Each butterfly takes 3 clocks (READ → CALC → WRITE). Samples are 18-bit internally, twiddles are 16-bit Q1.15 from a ROM, and every stage scales by ½, so values can never overflow.

**Bar heights.** For bins 1–64, power = re² + im², then a cheap log2 (the position of the leading 1, plus the next 3 bits as a fraction) turns it into a height in pixels. The log scale keeps quiet and loud sounds visible at the same time.

**Clock-domain crossing.** Bar heights pass to the video side through an asynchronous FIFO. Each side keeps its own pointer; pointers cross in Gray code (one bit changes per step, so a pointer sampled mid-change is never garbage) through two-flip-flop synchronizers. Each word carries a "first bar" flag, so the display can never get out of step with the frame.

**USB audio input.** The Mac sends each 14-bit sample as two bytes, `1hhhhhhh` then `0lllllll`. The top bit marks which half a byte is, so the receiver re-synchronizes on its own if it starts mid-sample. Whenever streamed samples are arriving, they replace the test tone automatically; if they stop for about 78 ms, the tone returns.

**Video.** A 640×480 @ 60 Hz timing generator, three TMDS encoders (8b/10b, DC-balanced), and Gowin `OSER10` serializers drive the HDMI connector as DVI.

## Verification

Every block was verified in simulation before going on the board. The reference is a **bit-exact Python golden model** (`python/fft_model.py`, `python/spectrum_model.py`) that reproduces the hardware's exact integer arithmetic. The model itself is checked against NumPy's floating-point FFT (within 5 LSB on a ±32,768 scale).

| Testbench | What it checks |
| --- | --- |
| `test_butterfly` | 3,000+ random and edge-case butterflies, bit-exact vs the model |
| `test_agu` | All 2,304 address pairs and twiddle indices for a 512-point FFT |
| `test_fft_core` | Impulse, tone, two tones, full-scale square, noise: all 512 bins bit-exact |
| `test_dsp_core` | Full chain (source → window → FFT → bar heights): every bar bit-exact over several frames; no overruns |
| `test_async_fifo` | 3,000 words across two unrelated clocks with random traffic; full/empty behavior |
| `test_uart_audio` | Bit-level serial stream, including mid-sample start and idle gaps: every sample recovered |
| `test_tmds`, `test_timing` | TMDS symbols decode exactly and stay DC-balanced; video sync timing |

14 tests across 9 testbenches, all passing (`cd sim && make`).

## Results

| Metric | Value |
| --- | --- |
| Timing | Met on all clocks, zero negative slack. Fmax: 70.2 MHz for `clk_sys` (needs 27), 71.0 MHz for `clk_pix` (needs 25.2) |
| Logic | 2,082 / 20,736 LUTs (11%) |
| Registers | 1,038 / 15,750 (7%) |
| Block RAM | 6 / 46 (14%) |
| DSP | 3.5 / 24 blocks (15%) |
| FFT time | 6,912 clocks = 0.26 ms per 512-point frame |
| Frequency resolution | 82.4 Hz per bin (42,187.5 Hz / 512) |
| Latency, sound to screen | 12.4 – 29 ms (frame fill 12.1 ms + processing 0.3 ms + up to one 16.7 ms video frame), computed from the design |

## Repository layout

```
rtl/
  fft/        butterfly, address generator, FFT core, dual-port RAM, twiddle ROM
  spectrum/   tone generator, capture, window loader, readout, async FIFO, display, dsp_core
  stream/     UART receiver, sample assembler
  hdmi/       video timing, TMDS encoder, HDMI transmitter
  top_spectrum.sv
constraints/  pin (.cst) and timing (.sdc) constraints
sim/          cocotb testbenches + Makefile
python/       golden models, ROM generator, stream_audio.py
spectrum/     Gowin project
```

## Build and run

**Requirements:** Gowin EDA, Icarus Verilog, openFPGALoader, Python 3 with `cocotb numpy pyserial`.

```bash
# simulate everything
cd sim && make

# build: open spectrum/spectrum.gprj in Gowin EDA -> Synthesize -> Place & Route
# flash
openFPGALoader -b tangnano20k spectrum/impl/pnr/spectrum.fs

# stream audio (WAV, 16-bit) and play it on the Mac at the same time
python python/stream_audio.py song.wav --play
python python/stream_audio.py --tone 1000     # or a test tone / --sweep
```

Generated ROMs (`twiddle_rom.sv`, `sine_rom.sv`, `hann_rom.sv`) come from `python/gen_roms.py`, so hardware and model share the same tables.

## Design decisions

- **One butterfly, not a parallel FFT.** At 640 clocks per sample, a single reused butterfly finishes a frame in 2% of the available time. A fully parallel FFT would need hundreds of multipliers for no benefit.
- **Scale by ½ every stage.** Guarantees no overflow at any input level, in exchange for a little precision on very quiet signals.
- **Bit-exact golden model.** "Close enough" comparisons hide rounding bugs; requiring exact integer matches caught them early.
- **Gray-code async FIFO, not a handshake.** Lets the audio side write a frame's 64 bars at full speed with no back-pressure, and makes the crossing easy to reason about.
- **Self-synchronizing serial framing.** One marker bit per byte costs 2 bits of resolution (14-bit audio) but makes the link recover from any dropped or extra byte by itself.

## Possible extensions

Log-spaced frequency bars, a scrolling spectrogram, 1024-point FFT, peak hold, and an I2S microphone input in place of the USB stream.
