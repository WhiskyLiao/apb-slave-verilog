# APB Slave — Verilog

AMBA APB4-compliant slave peripheral implemented in synthesisable Verilog.  
Specification reference: *ARM IHI0024E — AMBA APB Protocol Specification*.

---

## Features

- Full **APB4** signal support: `PREADY`, `PSLVERR`, `PSTRB` (byte-enable), `PPROT`
- Three-state FSM: **IDLE → SETUP → ACCESS** per the AMBA specification
- Zero wait-state transfers (single-cycle ACCESS phase)
- Internal **16 × 32-bit register file** (word-addressed)
- **Byte-granular writes** via `PSTRB`
- `PSLVERR` on misaligned or out-of-range addresses
- Back-to-back transfer support (no dead cycle required between transactions)
- Active-low synchronous reset (`PRESETn`) clears all registers and outputs
- Fully parameterised: address width, data width, and register count

---

## Repository Layout

```
.
├── rtl/
│   └── apb_slave.v       # Synthesisable APB4 slave
├── tb/
│   └── apb_slave_tb.v    # Self-checking testbench (23 test cases)
├── sim/                  # Simulation artefacts — git-ignored
├── Makefile
└── README.md
```

---

## Module Interface

```
module apb_slave #(
    parameter ADDR_WIDTH = 32,   // address bus width
    parameter DATA_WIDTH = 32,   // data bus width (32 or 64)
    parameter NUM_REGS   = 16    // number of registers (power-of-2)
) (
    // Global
    input  PCLK,          // bus clock
    input  PRESETn,       // active-low reset

    // Slave inputs
    input  [ADDR_WIDTH-1:0]   PADDR,    // byte address
    input  [2:0]              PPROT,    // protection attributes
    input                     PSEL,     // slave select
    input                     PENABLE,  // enable (ACCESS phase)
    input                     PWRITE,   // 1 = write, 0 = read
    input  [DATA_WIDTH-1:0]   PWDATA,   // write data
    input  [DATA_WIDTH/8-1:0] PSTRB,    // byte strobes

    // Slave outputs
    output [DATA_WIDTH-1:0]   PRDATA,   // read data
    output                    PREADY,   // transfer complete
    output                    PSLVERR   // transfer error
);
```

---

## APB Transfer State Machine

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

### Signal behaviour per phase

| Phase  | `PSEL` | `PENABLE` | `PREADY` | Description |
|--------|--------|-----------|----------|-------------|
| IDLE   | 0      | 0         | 0        | Bus idle |
| SETUP  | 1      | 0         | 0        | Address / control presented |
| ACCESS | 1      | 1         | 1        | Data transferred; `PSLVERR` valid |

---

## Address Map

The register file is word-addressed. With the default `NUM_REGS = 16`:

| Byte Address | Register |
|---|---|
| `0x00` | REG0 |
| `0x04` | REG1 |
| `0x08` | REG2 |
| … | … |
| `0x3C` | REG15 |

Accesses to misaligned addresses (bits [1:0] ≠ 0) or addresses above `(NUM_REGS-1)*4` return `PSLVERR = 1`.

---

## Write Strobes (PSTRB)

Each bit of `PSTRB` gates one byte lane of the write data:

| `PSTRB` | Bytes written |
|---------|---------------|
| `4'b0001` | [7:0] only |
| `4'b0011` | [15:0] |
| `4'b1111` | full 32-bit word |

Unasserted byte lanes retain their previous value.

---

## Simulation

**Requirements:** [Icarus Verilog](https://steveicarus.github.io/iverilog/) (`iverilog` / `vvp`)

```bash
# Run all tests
make run

# Open waveform in GTKWave (runs simulation first)
make waves

# Remove simulation artefacts
make clean
```

### Test cases

| ID | Description |
|----|-------------|
| TC1 | Write then read back all 16 registers |
| TC2 | Byte-strobe write — low byte only (`PSTRB=0001`) |
| TC2b | Byte-strobe write — high byte only (`PSTRB=1000`) |
| TC3 | Misaligned address → `PSLVERR` asserted |
| TC3b | Out-of-range address → `PSLVERR` asserted |
| TC4 | Back-to-back write transfers (no idle cycle) |
| TC5 | `PRESETn` clears register file |

Expected output:
```
Results: 23 PASS  /  0 FAIL
ALL TESTS PASSED
```

---

## Synthesis Notes

- Targets any synchronous FPGA or ASIC flow.
- No latches; all state held in `always @(posedge PCLK or negedge PRESETn)`.
- `NUM_REGS` must be a power of 2 for the `$clog2`-based address decode to work correctly.
- `PPROT` is wired to the port but not acted upon internally — extend the access-control logic in the ACCESS state as needed.

---

## License

MIT License — see [LICENSE](LICENSE) for details.
