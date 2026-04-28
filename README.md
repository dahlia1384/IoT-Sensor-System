# IoT Sensor System

A full-stack IoT sensor platform spanning embedded firmware, an FPGA hardware implementation, a REST/dashboard server, and a CLI monitoring tool. The system continuously samples up to **8 analog sensor channels** at 12-bit resolution, streams readings over UART as newline-delimited JSON, persists them in a SQLite database, and visualises them in a live browser dashboard.

---

## Table of Contents

- [Architecture](#architecture)
- [Repository Structure](#repository-structure)
- [Prerequisites](#prerequisites)
- [Quick Start](#quick-start)
- [Firmware](#firmware)
  - [Sensor Channels](#sensor-channels)
  - [ADC Specification](#adc-specification)
  - [Wire Protocol](#wire-protocol)
  - [Alarm System](#alarm-system)
  - [Building](#building-the-firmware)
  - [Porting to Real Hardware](#porting-to-real-hardware)
- [Server](#server)
  - [Installation](#installation)
  - [Running](#running)
  - [API Reference](#api-reference)
  - [Dashboard](#dashboard)
  - [Configuration](#configuration)
- [CLI Monitor](#cli-monitor)
- [Hardware / FPGA](#hardware--fpga)
  - [adc\_controller](#adc_controller)
  - [sensor\_interface](#sensor_interface)
  - [Simulation](#simulation)
  - [Synthesis Constraints](#synthesis-constraints)
- [End-to-End Data Flow](#end-to-end-data-flow)
- [Contributing](#contributing)

---

## Architecture

```
┌─────────────────────────────────────────────────────────┐
│                    Physical Layer                        │
│                                                          │
│   Analog Sensors (0–8)                                   │
│        │  voltage signals (0–3.3 V)                      │
│        ▼                                                 │
│   ┌──────────┐   SPI 1 MHz   ┌──────────────────────┐   │
│   │ MCP3208  │◄─────────────►│  FPGA / MCU          │   │
│   │ 8-ch ADC │               │  adc_controller.v    │   │
│   │ 12-bit   │               │  sensor_interface.v  │   │
│   └──────────┘               └──────────┬───────────┘   │
│                                         │ UART 115200    │
└─────────────────────────────────────────┼───────────────┘
                                          │
┌─────────────────────────────────────────▼───────────────┐
│                   Firmware (C / MCU)                     │
│                                                          │
│   hal.h ◄── hal_mock.c (sim) / hal_stm32.c (real MCU)   │
│       │                                                  │
│   adc.c  ──►  sensor_manager.c  ──►  protocol.c         │
│                                          │               │
│                                     UART TX  (JSON)      │
└─────────────────────────────────────────┼───────────────┘
                                          │  115200 baud
                             ─────────────▼─────────────
                            │      server/app.py         │
                            │   POST /api/data (ingest)  │
                            │   SQLite  sensors.db       │
                            │   GET  /api/sensors        │
                            │   GET  /api/sensors/<ch>/… │
                            │   GET  /                   │
                             ────────────────────────────
                                          ▲
                             ─────────────┴─────────────
                            │   tools/monitor.py         │
                            │   serial or API poll mode  │
                             ────────────────────────────
```

---

## Repository Structure

```
iot-sensor-system/
│
├── CMakeLists.txt               # Host simulation build (sensor_sim)
│
├── firmware/
│   ├── drivers/
│   │   ├── adc.h                # ADC public API & types
│   │   └── adc.c                # 8-channel 12-bit ADC driver
│   ├── hal/
│   │   ├── hal.h                # Hardware Abstraction Layer interface
│   │   └── hal_mock.c           # Mock HAL — runs on any host PC
│   ├── core/
│   │   ├── main.c               # Main loop (500 ms sample interval)
│   │   ├── sensor_manager.h     # Named sensor configs & alarm state
│   │   └── sensor_manager.c
│   └── protocol/
│       ├── protocol.h           # JSON-over-UART framing
│       └── protocol.c
│
├── server/
│   ├── app.py                   # Flask REST API + HTML dashboard
│   ├── db.py                    # SQLite data layer
│   ├── config.py                # Environment-based configuration
│   └── requirements.txt
│
├── tools/
│   └── monitor.py               # CLI live monitor (server or serial)
│
└── hardware/
    ├── rtl/
    │   ├── adc_controller.v     # SPI ADC master (MCP3208-compatible)
    │   └── sensor_interface.v   # Top-level FPGA module
    ├── testbench/
    │   └── tb_adc_controller.v  # Self-checking simulation testbench
    └── constraints/
        └── timing.xdc           # Xilinx timing constraints (50 MHz)
```

---

## Prerequisites

| Component | Requirement |
|-----------|-------------|
| Firmware simulation | GCC ≥ 9 or Clang ≥ 11, CMake ≥ 3.20 |
| Firmware cross-compile | `arm-none-eabi-gcc` toolchain |
| Server | Python ≥ 3.10 |
| CLI monitor (serial mode) | `pyserial` (`pip install pyserial`) |
| Hardware simulation | Icarus Verilog or ModelSim / Questa |
| Hardware synthesis | Vivado 2022+ (Xilinx) or Quartus (Intel) |

---

## Quick Start

### 1 — Simulate the firmware (no hardware needed)

```bash
cmake -B build -S .
cmake --build build
./build/sensor_sim        # streams JSON to stdout at 2 Hz
```

### 2 — Run the server

```bash
cd server
pip install -r requirements.txt
python app.py
# Open http://localhost:8080 in a browser
```

### 3 — Pipe the simulator into the server

```bash
# Forward simulated readings to the server, then open the dashboard
./build/sensor_sim | python tools/monitor.py --serial - --server http://localhost:8080
```

---

## Firmware

### Sensor Channels

Eight analog input channels are pre-configured with human-readable names and alarm thresholds:

| Ch | Name | Lo Alarm (mV) | Hi Alarm (mV) | Typical use |
|----|------|:---:|:---:|-------------|
| 0 | `temperature_0` | 100 | 3000 | NTC thermistor or TMP36 |
| 1 | `temperature_1` | 100 | 3000 | Secondary temperature probe |
| 2 | `humidity_0` | 200 | 3100 | Capacitive humidity sensor |
| 3 | `humidity_1` | 200 | 3100 | Secondary humidity probe |
| 4 | `pressure_0` | 500 | 2800 | Barometric pressure transducer |
| 5 | `light_0` | 0 | 3300 | Photodiode / LDR |
| 6 | `voltage_rail` | 3000 | 3300 | 3.3 V power-rail monitor |
| 7 | `battery` | 1500 | 3300 | Battery voltage divider |

Channel names and thresholds are defined in [firmware/core/sensor_manager.c](firmware/core/sensor_manager.c) and can be changed at compile time.

### ADC Specification

| Parameter | Value |
|-----------|-------|
| Channels | 8 (single-ended) |
| Resolution | 12 bit |
| Reference voltage | 3300 mV |
| Max raw value | 4095 |
| Conversion timeout | 10 ms |
| Channel settle time | 10 µs |
| Sample interval | 500 ms (all 8 channels per frame) |

Voltage conversion formula used by `adc_raw_to_mv()`:

```
millivolts = (raw × 3300) / 4095
```

### Wire Protocol

Readings are serialised as **newline-delimited JSON** (NDJSON) over UART at **115200 8N1**. One line is emitted per sample cycle.

**Frame structure:**

```json
{
  "seq": 42,
  "sensors": [
    { "ch": 0, "name": "temperature_0", "raw": 2867, "mv": 2310, "ts": 5021, "alarm": false },
    { "ch": 1, "name": "temperature_1", "raw": 1540, "mv": 1241, "ts": 5037, "alarm": false },
    { "ch": 2, "name": "humidity_0",    "raw": 3012, "mv": 2427, "ts": 5052, "alarm": false }
  ]
}
```

| Field | Type | Description |
|-------|------|-------------|
| `seq` | uint32 | Monotonically increasing frame counter, wraps at 2³²−1 |
| `sensors[].ch` | uint8 | ADC channel index (0–7) |
| `sensors[].name` | string | Human-readable sensor name |
| `sensors[].raw` | uint16 | Raw 12-bit ADC value (0–4095) |
| `sensors[].mv` | int32 | Converted voltage in millivolts |
| `sensors[].ts` | uint32 | Firmware timestamp in milliseconds since boot |
| `sensors[].alarm` | bool | `true` if voltage is outside the configured thresholds |

### Alarm System

An alarm is raised on a channel when its voltage falls **below the low threshold** or rises **above the high threshold** (see the sensor channel table above). The `alarm` field is set per-reading in each JSON frame. The server preserves this flag in the database and surfaces it in the dashboard (red card highlight) and the CLI monitor (`ALARM` status column).

### Building the Firmware

**Host simulation** (mock HAL, no hardware required):

```bash
cmake -B build -S .
cmake --build build
# Binary: build/sensor_sim  (Windows: build/sensor_sim.exe)
```

**Cross-compile for ARM Cortex-M** (requires `arm-none-eabi-gcc`):

Uncomment and fill in the cross-compile section at the bottom of [CMakeLists.txt](CMakeLists.txt), then:

```bash
cmake -B build-arm -S . -DCMAKE_TOOLCHAIN_FILE=arm-none-eabi.cmake
cmake --build build-arm
```

The resulting ELF can be flashed with OpenOCD, ST-Link, or J-Link depending on your target board.

### Porting to Real Hardware

The firmware isolates all hardware access behind the HAL interface declared in [firmware/hal/hal.h](firmware/hal/hal.h). To target a real microcontroller:

1. Create `firmware/hal/hal_<target>.c` (e.g. `hal_stm32.c`).
2. Implement every function in the table below.
3. Add the new file to the cross-compile target in `CMakeLists.txt`.

| Function | Description |
|----------|-------------|
| `hal_system_init()` | Clock tree, peripherals init |
| `hal_adc_clock_enable()` | Enable ADC peripheral clock |
| `hal_adc_set_resolution(bits)` | Configure ADC resolution register |
| `hal_adc_set_vref(mv)` | Select voltage reference |
| `hal_adc_enable()` | Power on and enable ADC |
| `hal_adc_calibrate()` | Run built-in self-calibration |
| `hal_adc_select_channel(mux)` | Set MUX select bits |
| `hal_adc_start_conversion()` | Trigger a single conversion |
| `hal_adc_conversion_done()` | Return `true` when result is ready |
| `hal_adc_read_result()` | Return the 12-bit result |
| `hal_get_tick_ms()` | Millisecond tick counter (wraps ok) |
| `hal_delay_ms(ms)` | Blocking millisecond delay |
| `hal_delay_us(us)` | Blocking microsecond delay |
| `hal_uart_init(baud)` | Configure UART peripheral |
| `hal_uart_write(buf, len)` | Blocking UART transmit |
| `hal_wdt_kick()` | Kick the watchdog timer |

The mock implementation in [firmware/hal/hal_mock.c](firmware/hal/hal_mock.c) serves as a reference: it generates synthetic waveforms (sine, ramp, square, DC) on each channel so the full firmware stack can be tested without any hardware.

---

## Server

The server is a single-file **Flask** application backed by **SQLite**. It accepts ingest POSTs from the firmware (or the monitor tool in serial-forwarding mode) and exposes a REST API plus a browser dashboard.

### Installation

```bash
cd server
pip install -r requirements.txt   # flask>=3.0
```

### Running

```bash
python app.py
# Listening on 0.0.0.0:8080
```

### API Reference

#### `POST /api/data` — Ingest sensor readings

Accepts the exact JSON frame format produced by the firmware.

**Request body:**

```json
{
  "seq": 42,
  "sensors": [
    { "ch": 0, "name": "temperature_0", "raw": 2867, "mv": 2310, "ts": 5021, "alarm": false }
  ]
}
```

**Response `200`:**

```json
{ "ok": true, "count": 8 }
```

**Response `400`:**

```json
{ "error": "no sensor data" }
```

---

#### `GET /api/sensors` — Latest reading per channel

Returns one object per channel containing its most recent reading.

**Response `200`:**

```json
[
  {
    "id": 412,
    "seq": 51,
    "channel": 0,
    "name": "temperature_0",
    "raw": 2950,
    "mv": 2377,
    "ts_fw": 25500,
    "ts_server": 1714235612.843,
    "alarm": 0
  }
]
```

| Field | Description |
|-------|-------------|
| `ts_fw` | Firmware timestamp (ms since MCU boot) |
| `ts_server` | Unix timestamp recorded by the server on receipt |
| `alarm` | `1` if the reading was in alarm, `0` otherwise |

---

#### `GET /api/sensors/<channel>/history` — Historical readings

Returns the last N readings for a single channel, newest first.

**Query parameters:**

| Param | Default | Max | Description |
|-------|---------|-----|-------------|
| `limit` | `100` | `1000` | Number of readings to return |

**Example:**

```
GET /api/sensors/0/history?limit=50
```

**Response `200`:** array of reading objects in the same format as `/api/sensors`.

---

#### `GET /api/status` — Server statistics

```json
{
  "total_readings": 14832,
  "active_channels": 8
}
```

---

### Dashboard

Opening `http://localhost:8080` in a browser shows the live dashboard. It **auto-refreshes every 2 seconds** and displays:

- A card per sensor showing channel number, name, current voltage in mV, raw ADC value, and an alarm badge when the reading is out of range.
- A line chart of the last 60 readings for channel 0.
- A status bar showing total reading count, active channel count, and current time.

Alarm cards are highlighted with a red border and red value text.

### Configuration

All settings can be overridden with environment variables before starting the server:

| Variable | Default | Description |
|----------|---------|-------------|
| `HOST` | `0.0.0.0` | Interface to bind |
| `PORT` | `8080` | TCP port |
| `DB_PATH` | `server/sensors.db` | Path to the SQLite database file |

Example:

```bash
PORT=9000 DB_PATH=/data/sensors.db python app.py
```

---

## CLI Monitor

[tools/monitor.py](tools/monitor.py) provides a live terminal view of the sensor system in two independent modes.

### Server-poll mode (default)

Polls the REST API and redraws the terminal at a configurable interval.

```bash
python tools/monitor.py
# or:
python tools/monitor.py --server http://192.168.1.50:8080 --interval 0.5
```

```
  IoT Sensor Monitor  14:22:07  readings=1204  channels=8

  CH   Name               mV      Level                          Status
  ─────────────────────────────────────────────────────────────────────
  0    temperature_0      2310    [####################--------]  ok
  1    temperature_1      1241    [###########-----------------]  ok
  2    humidity_0         2427    [#####################-------]  ok
  3    humidity_1         2380    [#####################-------]  ok
  4    pressure_0          660    [######----------------------]  ok
  5    light_0            1649    [##############--------------]  ok
  6    voltage_rail       3201    [############################]  ok
  7    battery            2100    [##################----------]  ok
```

### Serial mode

Reads the NDJSON stream directly from a UART/USB-serial port. Optionally forwards each frame to the server so both the terminal and the browser dashboard update in real time.

```bash
# Display only
python tools/monitor.py --serial COM3

# Display and forward to server
python tools/monitor.py --serial /dev/ttyUSB0 --baud 115200 --server http://localhost:8080
```

### Options

| Flag | Default | Description |
|------|---------|-------------|
| `--server URL` | `http://localhost:8080` | Server base URL |
| `--interval SECS` | `1.0` | Poll interval (server-poll mode) |
| `--serial PORT` | — | Serial port; enables serial mode |
| `--baud RATE` | `115200` | Baud rate (serial mode) |
| `--no-forward` | off | Disable forwarding serial frames to the server |

---

## Hardware / FPGA

The `hardware/` directory contains a standalone Verilog implementation of the same sensor interface. It is suitable for FPGA-based designs where the ADC task runs entirely in logic without a soft-core processor.

### adc\_controller

**File:** [hardware/rtl/adc_controller.v](hardware/rtl/adc_controller.v)

A parameterised SPI master compatible with the **MCP3208** (and equivalent 8-channel, 12-bit SPI ADC chips). It continuously scans all channels and presents results on a simple valid/data bus.

**Parameters:**

| Parameter | Default | Description |
|-----------|---------|-------------|
| `CLK_HZ` | `50_000_000` | System clock frequency in Hz |
| `SPI_HZ` | `1_000_000` | Target SPI clock frequency in Hz |
| `CHANNELS` | `8` | Number of channels to scan |

**Ports:**

| Port | Dir | Width | Description |
|------|-----|-------|-------------|
| `clk` | in | 1 | System clock |
| `rst_n` | in | 1 | Active-low synchronous reset |
| `spi_cs_n` | out | 1 | SPI chip-select (active low) |
| `spi_clk` | out | 1 | SPI clock (mode 0,0) |
| `spi_mosi` | out | 1 | Master-out / slave-in |
| `spi_miso` | in | 1 | Master-in / slave-out |
| `out_channel` | out | 3 | Channel index of the current result |
| `out_data` | out | 12 | 12-bit conversion result |
| `out_valid` | out | 1 | Pulses high for one clock when result is valid |
| `busy` | out | 1 | High during an active SPI transfer |

**SPI frame (18 SCK cycles per conversion):**

```
SCK:  1  2  3  4  5  6   7   8   9  10  11  12  13  14  15  16  17  18
MOSI: 1  1  D2 D1 D0 0   0   0   0  0   0   0   0   0   0   0   0   0
             └─channel─┘  └null
MISO: x  x  x  x  x  x   B11 B10 B9 B8  B7  B6  B5  B4  B3  B2  B1  B0
                           └────────── 12-bit result, MSB first ────────┘
```

### sensor\_interface

**File:** [hardware/rtl/sensor_interface.v](hardware/rtl/sensor_interface.v)

Top-level module that wraps `adc_controller` and adds:

- **Sample buffer** — stores the latest 12-bit reading per channel in registers.
- **UART TX** — 8N1 transmitter that streams a compact ASCII frame whenever all 8 channels have a fresh reading.
- **Alarm LEDs** — 8-bit output, one bit per channel, asserted when a reading is below 50 or above 4000 counts.
- **Activity LED** — toggles on each transmitted frame as a heartbeat indicator.

**ASCII frame format (32 bytes per frame):**

```
7FF,3A2,100,FFF,001,800,600,ABC\n
│   │                           └─ LF (0x0A)
│   └─ ch1 (3 uppercase hex digits)
└─ ch0
```

**Parameters:**

| Parameter | Default | Description |
|-----------|---------|-------------|
| `CLK_HZ` | `50_000_000` | System clock in Hz |
| `BAUD` | `115200` | UART baud rate |
| `CHANNELS` | `8` | Number of ADC channels |

**Alarm thresholds (compile-time constants):**

| Constant | Counts | Approx. voltage | Meaning |
|----------|--------|-----------------|---------|
| `ALARM_LO` | 50 | 40 mV | Under-voltage |
| `ALARM_HI` | 4000 | 3.22 V | Over-voltage |

### Simulation

Run the self-checking testbench with **Icarus Verilog**:

```bash
iverilog -o sim.out \
  hardware/rtl/adc_controller.v \
  hardware/testbench/tb_adc_controller.v

vvp sim.out
```

Expected output (2 complete scan cycles = 16 conversions):

```
[OK]   ch=0  data=0ab  @...
[OK]   ch=1  data=1ab  @...
[OK]   ch=2  data=2ab  @...
...
[OK]   ch=7  data=7ab  @...
[OK]   ch=0  data=0ab  @...
...
=== PASS: 16 conversions verified, 0 errors ===
```

The testbench models a MCP3208-like SPI slave that returns `channel * 256 + 0xAB` for each channel and verifies every `out_valid` pulse against the expected value. A 200 ms simulation timeout catches any hang.

### Synthesis Constraints

**File:** [hardware/constraints/timing.xdc](hardware/constraints/timing.xdc)

Targeting a **Xilinx Artix-7** board (e.g. Digilent Arty A7) at 50 MHz. Defines:

- Primary clock `clk_50` at 20 ns period on pin `E3`.
- Derived generated clock for the 1 MHz SPI clock.
- Input/output delays for all SPI signals (±8 ns / ±2 ns margins).
- False paths for the UART TX output and all LED outputs.
- False path for the asynchronous reset input.

Adjust the clock pin in the XDC to match your board's oscillator before running synthesis.

---

## End-to-End Data Flow

```
Analog sensor voltage (0–3.3 V)
        │
        ▼
  MCP3208 / internal MCU ADC
        │
        ▼  raw 12-bit value
  adc.c → adc_read_all()
        │
        ▼  adc_sample_t[8]  (raw, millivolts, timestamp)
  sensor_manager.c → sensor_manager_update()
    • applies per-channel alarm thresholds
    • attaches human-readable sensor name
        │
        ▼  sensor_t[8]  (config + reading + alarm flag)
  protocol.c → proto_send_readings()
    • serialises all 8 channels to JSON
    • writes frame + newline via hal_uart_write()
        │
        ▼  115200 baud UART / USB-serial adapter
  tools/monitor.py  (optional, serial mode)
    • renders ASCII bar-chart in terminal
    • forwards frame via HTTP POST
        │
        ▼  HTTP POST /api/data
  server/app.py → db.insert_readings()
    • validates JSON payload
    • timestamps with server Unix time
    • writes all 8 readings atomically to SQLite
        │
        ├─► GET /api/sensors          → latest reading per channel (JSON)
        ├─► GET /api/sensors/N/history → last N readings for channel N (JSON)
        ├─► GET /api/status           → total readings + active channels (JSON)
        └─► GET /                     → live browser dashboard (HTML + Chart.js)
```

---

## Contributing

1. Fork the repository.
2. Create a feature branch: `git checkout -b feature/my-change`
3. Make your changes and verify the firmware compiles cleanly:
   ```bash
   cmake -B build && cmake --build build
   ```
4. Verify the Verilog testbench still passes:
   ```bash
   iverilog -o sim.out hardware/rtl/adc_controller.v hardware/testbench/tb_adc_controller.v
   vvp sim.out
   ```
5. Open a pull request against `main`.
