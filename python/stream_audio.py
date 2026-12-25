"""Stream audio from the Mac to the FPGA over the board's USB serial link.

The FPGA shows the spectrum of whatever you send, live on the monitor.

Usage (board flashed with the spectrum design, Gowin's programmer NOT holding the port):
    python python/stream_audio.py song.wav            # stream a WAV file
    python python/stream_audio.py song.wav --play     # ...and play it out loud in sync
    python python/stream_audio.py --tone 1000         # a 1 kHz test tone (should light bin 12)
    python python/stream_audio.py --sweep             # a slow sweep 100 Hz -> 5 kHz
    python python/stream_audio.py --list              # show serial ports

To turn an MP3/M4A into a WAV, macOS has a built-in converter:
    afconvert -f WAVE -d LEI16@44100 song.mp3 song.wav

Wire format (must match rtl/stream/sample_assembler.sv): each sample is 14-bit signed,
sent as two bytes,  1hhhhhhh  then  0lllllll  (top 7 bits, then bottom 7 bits).
Bit 7 marks which half a byte is, so the FPGA re-syncs on its own.

Rate: the FPGA's FFT bins assume 27 MHz / 640 = 42,187.5 samples/s, so audio is
resampled to that. 2 bytes x 10 bits per byte (8N1) x 42,187.5 = 843,750 baud, which
fits in the 1,000,000 baud link (27 clocks per bit at 27 MHz).
"""

import argparse
import subprocess
import sys
import time
import wave

import numpy as np

FS = 27_000_000 / 640       # 42,187.5 samples per second
BAUD = 1_000_000
CHUNK = 1024                # samples per write (~24 ms)


def encode(samples_14bit) -> bytes:
    """14-bit signed ints -> the 2-byte-per-sample wire format."""
    s = np.asarray(samples_14bit, dtype=np.int64) & 0x3FFF
    hi = 0x80 | ((s >> 7) & 0x7F)
    lo = s & 0x7F
    out = np.empty(2 * len(s), dtype=np.uint8)
    out[0::2] = hi
    out[1::2] = lo
    return out.tobytes()


def to_14bit(x, peak=0.9):
    """Float audio -> 14-bit ints, normalized so the loudest point is `peak` of full scale."""
    x = np.asarray(x, dtype=np.float64)
    m = np.max(np.abs(x)) or 1.0
    return np.round(x / m * peak * 8191).astype(np.int64)


def load_wav(path):
    with wave.open(path, "rb") as w:
        rate, ch, width, n = w.getframerate(), w.getnchannels(), w.getsampwidth(), w.getnframes()
        raw = w.readframes(n)
    if width != 2:
        sys.exit(f"{path}: need 16-bit WAV (convert with afconvert -d LEI16@44100)")
    x = np.frombuffer(raw, dtype="<i2").astype(np.float64).reshape(-1, ch).mean(axis=1)
    t_out = np.arange(int(len(x) * FS / rate)) / FS        # resample to FS
    return np.interp(t_out, np.arange(len(x)) / rate, x)


def make_tone(freq, seconds):
    t = np.arange(int(seconds * FS)) / FS
    return np.sin(2 * np.pi * freq * t)


def make_sweep(f0, f1, seconds):
    t = np.arange(int(seconds * FS)) / FS
    k = np.log(f1 / f0) / seconds                  # exponential sweep
    return np.sin(2 * np.pi * f0 * (np.exp(k * t) - 1) / k)


def find_port():
    from serial.tools import list_ports
    ports = sorted(p.device for p in list_ports.comports()
                   if "usbserial" in p.device or "usbmodem" in p.device)
    ports = [p for p in ports if "/cu." in p] or ports
    if not ports:
        sys.exit("No USB serial port found. Is the board plugged in? Try --list.")
    # The board shows two ports (JTAG + UART); the UART one is usually listed last.
    return ports[-1]


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("wav", nargs="?", help="16-bit WAV file to stream")
    ap.add_argument("--tone", type=float, help="stream a test tone at this frequency (Hz)")
    ap.add_argument("--sweep", action="store_true", help="stream a 100 Hz -> 5 kHz sweep")
    ap.add_argument("--seconds", type=float, default=15, help="length of tone/sweep")
    ap.add_argument("--play", action="store_true", help="also play the WAV on the Mac's speakers")
    ap.add_argument("--port", help="serial port (default: auto-detect)")
    ap.add_argument("--baud", type=int, default=BAUD)
    ap.add_argument("--list", action="store_true", help="list serial ports and exit")
    args = ap.parse_args()

    import serial
    from serial.tools import list_ports

    if args.list:
        for p in list_ports.comports():
            print(p.device, "-", p.description)
        return

    if args.tone:
        audio, what = make_tone(args.tone, args.seconds), f"{args.tone:g} Hz tone"
    elif args.sweep:
        audio, what = make_sweep(100, 5000, args.seconds), "100 Hz -> 5 kHz sweep"
    elif args.wav:
        audio, what = load_wav(args.wav), args.wav
    else:
        ap.error("give a WAV file, --tone, or --sweep")

    data = encode(to_14bit(audio))
    port = args.port or find_port()
    print(f"Streaming {what}: {len(audio) / FS:.1f} s at {FS:,.1f} samples/s "
          f"to {port} @ {args.baud:,} baud. Ctrl+C to stop.")

    player = None
    with serial.Serial(port, args.baud, write_timeout=2) as ser:
        if args.play and args.wav:
            player = subprocess.Popen(["afplay", args.wav])
        t0 = time.perf_counter()
        try:
            for start in range(0, len(audio), CHUNK):
                ser.write(data[2 * start: 2 * (start + CHUNK)])
                # pace to real time: don't run ahead of where the audio should be
                ahead = (start + CHUNK) / FS - (time.perf_counter() - t0)
                if ahead > 0:
                    time.sleep(ahead)
        except KeyboardInterrupt:
            print("\nstopped")
        finally:
            if player:
                player.terminate()
    print("done")


if __name__ == "__main__":
    main()
