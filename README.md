# APB Slave — Verilog

An AMBA APB4-compliant slave peripheral implemented in synthesisable Verilog. Provides an internal register file with byte-granular writes, wait-state and error signalling, per the *ARM IHI0024E — AMBA APB Protocol Specification*.

## Features

- Full AMBA APB4 protocol compliance (SETUP + ACCESS two-phase transfer)
- Three-state FSM: IDLE → SETUP → ACCESS per the AMBA specification
- Zero wait-state transfers (single-cycle ACCESS phase)
- Internal 16 × 32-bit register file (word-addressed)
- Byte-granular writes via `PSTRB`
- `PSLVERR` on misaligned or out-of-range addresses
- Back-to-back transfer support (no dead cycle between transactions)
- Active-low synchronous reset (`PRESETn`) clears all registers and outputs
- Parameterisable address width, data width, and register count

## Repository Layout

```
.
├── rtl/
│   └── apb_slave.v        # Synthesisable APB4 slave
├── tb/
│   └── apb_slave_tb.v     # Self-checking testbench
├── sim/                   # Simulation artefacts (git-ignored)
├── Makefile               # Icarus Verilog simulation flow
├── LICENSE
└── README.md
```

## Parameters

| Parameter | Default | Description |
|-----------|---------|-------------|
| `ADDR_WIDTH` | 32 | Address bus width in bits |
| `DATA_WIDTH` | 32 | Data bus width in bits (32 or 64) |
| `NUM_REGS` | 16 | Number of registers (power of 2) |

## Ports

### Global

| Port | Direction | Description |
|------|-----------|-------------|
| `PCLK` | input | Bus clock |
| `PRESETn` | input | Active-low synchronous reset |

### Slave Inputs

| Port | Direction | Description |
|------|-----------|-------------|
| `PADDR` | input | Byte address |
| `PPROT` | input | Protection attributes (3 bits) |
| `PSEL` | input | Slave select |
| `PENABLE` | input | Enable (ACCESS phase) |
| `PWRITE` | input | 1 = write, 0 = read |
| `PWDATA` | input | Write data |
| `PSTRB` | input | Byte strobes |

### Slave Outputs

| Port | Direction | Description |
|------|-----------|-------------|
| `PRDATA` | output | Read data |
| `PREADY` | output | Transfer complete |
| `PSLVERR` | output | Transfer error |

## Operation

The slave implements the three-state APB transfer FSM:

```
         PSEL=0
           ┌──────────────────────────────────┐
           │                                  │
           ▼                                  │
        ┌──────┐   PSEL=1, PENABLE=0   ┌──────────┐
        │ IDLE │ ─────────────────────► │  SETUP   │
        └──────┘                        └──────────┘
                                             │
                              PSEL=1,        │
                              PENABLE=1      │
                                             ▼
                                       ┌──────────┐
                                       │  ACCESS  │  PREADY=1
                                       └──────────┘
                                             │
                         ┌───────────────────┘
                         │
              PSEL=1, PENABLE=0?
              ┌── yes ──►  SETUP   (back-to-back)
              └── no  ──►  IDLE
```

| Phase  | `PSEL` | `PENABLE` | `PREADY` | Description |
|--------|--------|-----------|----------|-------------|
| IDLE   | 0      | 0         | 0        | Bus idle |
| SETUP  | 1      | 0         | 0        | Address / control presented |
| ACCESS | 1      | 1         | 1        | Data transferred; `PSLVERR` valid |

### Write Strobes (PSTRB)

Each bit of `PSTRB` gates one byte lane of the write data; unasserted lanes retain their previous value.

| `PSTRB` | Bytes written |
|---------|---------------|
| `4'b0001` | [7:0] only |
| `4'b0011` | [15:0] |
| `4'b1111` | full 32-bit word |

## Address Map

The register file is word-addressed. With the default `NUM_REGS = 16`:

| Byte Address | Register |
|--------------|----------|
| `0x00` | REG0 |
| `0x04` | REG1 |
| `0x08` | REG2 |
| … | … |
| `0x3C` | REG15 |

Accesses to misaligned addresses (bits [1:0] ≠ 0) or addresses above `(NUM_REGS-1)*4` return `PSLVERR = 1`.

## Instantiation

```verilog
apb_slave #(
    .ADDR_WIDTH(32),
    .DATA_WIDTH(32),
    .NUM_REGS  (16)
) u_apb_slave (
    .PCLK   (clk),
    .PRESETn(rst_n),

    // Slave inputs
    .PADDR  (PADDR),
    .PPROT  (PPROT),
    .PSEL   (PSEL),
    .PENABLE(PENABLE),
    .PWRITE (PWRITE),
    .PWDATA (PWDATA),
    .PSTRB  (PSTRB),

    // Slave outputs
    .PRDATA (PRDATA),
    .PREADY (PREADY),
    .PSLVERR(PSLVERR)
);
```

## Simulation

Requires [Icarus Verilog](https://steveicarus.github.io/iverilog/) (`iverilog` / `vvp`). Optional [GTKWave](https://gtkwave.sourceforge.net/) for waveforms.

```bash
make run      # compile RTL + testbench and run the simulation
make waves    # run, then open the waveform in GTKWave
make clean    # remove the sim/ build directory
```

Build artefacts (the compiled binary, `*.vcd`, and `sim.log`) are written to the git-ignored `sim/` directory.

### Test Cases

| ID | Description |
|----|-------------|
| TC1 | Write then read back all 16 registers |
| TC2 | Byte-strobe write — low byte only (`PSTRB=0001`) |
| TC2b | Byte-strobe write — high byte only (`PSTRB=1000`) |
| TC3 | Misaligned address → `PSLVERR` asserted |
| TC3b | Out-of-range address → `PSLVERR` asserted |
| TC4 | Back-to-back write transfers (no idle cycle) |
| TC5 | `PRESETn` clears the register file |

Expected output:

```
Results: 23 PASS  /  0 FAIL
ALL TESTS PASSED
```

## Synthesis Notes

- Targets any synchronous FPGA or ASIC flow.
- No latches; all state is held in `always @(posedge PCLK or negedge PRESETn)`.
- `NUM_REGS` must be a power of 2 for the `$clog2`-based address decode to work correctly.
- `PPROT` is wired to the port but not acted upon internally — extend the access-control logic in the ACCESS state as needed.

## License

Released under the MIT License — see [LICENSE](LICENSE).
