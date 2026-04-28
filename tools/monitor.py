#!/usr/bin/env python3
"""
IoT Sensor System — CLI Monitor

Modes:
  server  (default)  Poll the REST API and display live readings.
  serial             Read NDJSON from a serial port, display, and optionally
                     forward to the server.

Usage:
  python monitor.py [--server URL] [--interval SECS]
  python monitor.py --serial COM3 [--baud 115200] [--server URL]
"""
import argparse
import json
import os
import sys
import time

try:
    import requests
except ImportError:
    sys.exit("Install requests:  pip install requests")

VREF_MV   = 3300
BAR_WIDTH = 28


def _bar(mv):
    filled = max(0, min(int(BAR_WIDTH * mv / VREF_MV), BAR_WIDTH))
    return "[" + "#" * filled + "-" * (BAR_WIDTH - filled) + "]"


def _clear():
    os.system("cls" if os.name == "nt" else "clear")


def _header(extra=""):
    print(f"  IoT Sensor Monitor  {time.strftime('%H:%M:%S')}  {extra}")
    print()


def poll_server(base_url: str, interval: float) -> None:
    session = requests.Session()
    while True:
        try:
            sensors = session.get(f"{base_url}/api/sensors", timeout=3).json()
            stats   = session.get(f"{base_url}/api/status",  timeout=3).json()
        except Exception as exc:
            print(f"\r  [!] {exc}   ", end="", flush=True)
            time.sleep(interval)
            continue

        _clear()
        _header(f"readings={stats.get('total_readings',0)}  channels={stats.get('active_channels',0)}")
        print(f"  {'CH':<4} {'Name':<18} {'mV':>6}  {'Level':<{BAR_WIDTH+2}}  Status")
        print("  " + "-" * (4 + 18 + 6 + BAR_WIDTH + 14))
        for s in sensors:
            status = "ALARM" if s.get("alarm") else "ok"
            print(f"  {s['channel']:<4} {s.get('name','?'):<18} {s['mv']:>6}  {_bar(s['mv'])}  {status}")
        print()
        time.sleep(interval)


def read_serial(port: str, baud: int, server_url: str | None) -> None:
    try:
        import serial  # type: ignore
    except ImportError:
        sys.exit("Install pyserial:  pip install pyserial")

    session = requests.Session() if server_url else None
    with serial.Serial(port, baud, timeout=1) as ser:
        print(f"  Listening on {port} @ {baud} baud …  (Ctrl-C to quit)")
        while True:
            raw = ser.readline().decode("utf-8", errors="replace").strip()
            if not raw:
                continue
            try:
                frame = json.loads(raw)
            except json.JSONDecodeError:
                continue

            ts      = time.strftime("%H:%M:%S")
            sensors = frame.get("sensors", [])
            print(f"\n[{ts}] seq={frame.get('seq','?')}  ({len(sensors)} sensors)")
            print(f"  {'CH':<4} {'Name':<18} {'mV':>6}  {'Level':<{BAR_WIDTH+2}}  Status")
            for s in sensors:
                status = "ALARM" if s.get("alarm") else "ok"
                print(f"  {s['ch']:<4} {s.get('name','?'):<18} {s['mv']:>6}  {_bar(s['mv'])}  {status}")

            if session and server_url:
                try:
                    session.post(f"{server_url}/api/data", json=frame, timeout=2)
                except Exception:
                    pass


def main() -> None:
    p = argparse.ArgumentParser(description="IoT Sensor System Monitor")
    p.add_argument("--server",   default="http://localhost:8080",
                   help="Server base URL (default: http://localhost:8080)")
    p.add_argument("--interval", type=float, default=1.0,
                   help="Poll interval in seconds (default: 1)")
    p.add_argument("--serial",   default=None,
                   help="Serial port, e.g. COM3 or /dev/ttyUSB0")
    p.add_argument("--baud",     type=int, default=115200,
                   help="Serial baud rate (default: 115200)")
    p.add_argument("--no-forward", action="store_true",
                   help="Don't forward serial data to server")
    args = p.parse_args()

    fwd = None if args.no_forward else args.server
    if args.serial:
        read_serial(args.serial, args.baud, fwd)
    else:
        poll_server(args.server, args.interval)


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        print("\n  Stopped.")
