# AMBA APB4 Peripheral Controller — System Architecture & Specification

## 1. Protocol Compliance & Design Assumptions

This controller implements the **ARM AMBA APB Protocol v2.0 / APB4 (IHI 0024C)** slave specification.

### Explicit Design Assumptions
1. **Data Widths**: `DATA_WIDTH` must be a byte-multiple power of two (`8`, `16`, or `32`, default `32`). `STRB_WIDTH = DATA_WIDTH / 8`.
2. **Minimum Register Count**: `NUM_REGS >= 5` so architectural registers `CTRL` (0), `STATUS` (1), `INT_EN` (2), `INT_STATUS` (3), at least one `DATA` slot, and `PERIPH_ID` (`NUM_REGS - 1`) coexist cleanly.
3. **Word-Aligned Addressing**: Addresses must be aligned to `DATA_WIDTH / 8` bytes (lower `$clog2(DATA_WIDTH/8)` bits equal to zero); unaligned accesses assert `PSLVERR`.
4. **Reset Convention**: Asynchronous active-low `presetn` per ARM APB specification; all flip-flops reset cleanly to deterministic defaults (`CTRL = 0x1`, all other registers `0x0`, `PERIPH_ID = PERIPH_ID`).
5. **PSTRB on Reads**: Per AMBA APB4 §3.1.4, masters drive `PSTRB = 0` during reads. The slave ignores `PSTRB` on read cycles while `apb_protocol_assertions` flags nonzero read strobes as a bus violation.
6. **PPROT Policy** (when `EN_PROT_CHECK = 1`):
   - `PPROT[2] == 1` (instruction access) is always rejected with `PSLVERR` because this is a data peripheral.
   - `PPROT[0] == 0` (unprivileged write) is rejected when `CTRL.PRIV_ONLY == 1`.
   - `PPROT[1] == 1` (non-secure access) is rejected when `CTRL.SEC_ONLY == 1`.

---

## 2. Top-Level Block Diagram

```text
                       +-------------------------------------------------------------------+
                       |                        apb_peripheral_top                         |
                       |                                                                   |
  pclk, presetn ------>+----+---------------------------+                                  |
                       |    |                           |                                  |
  psel, penable ------>|  +-v--------------+     +------v-----------+                      |
                       |  |  apb_slave_if  |     | apb_addr_decoder |<----- paddr          |
                       |  | (FSM & Waits)  |     | (Align & Bounds) |                      |
                       |  +---+--------+---+     +--+------+-----+--+                      |
                       |      |        |            |      |     |                         |
                       |  access_ph  wait_done  reg_idx  valid  align/oob_err              |
                       |      |        |            |      |     |                         |
                       |      |        +----+       |      |     |                         |
                       |      +----------+  |       |      |     |                         |
                       |                 v  v       v      v     |                         |
  pwrite, pstrb,       |             +---+--+-------+------+--+  |                         |
  pprot -------------->|------------>|     apb_write_ctrl     |  |                         |
                       |             | (PSTRB & PPROT Check)  |  |                         |
                       |             +----+--------------+----+  |                         |
                       |                  |              |       |                         |
                       |            reg_wr_en,      ro_wr_err,   |                         |
                       |            w1c_wr_en,      prot_err     |                         |
                       |            byte_en              |       |                         |
                       |                  |              v       v                         |
                       |                  |        +-----+-------+-----+                   |
                       |                  |        |   apb_resp_gen    +---> pready        |
                       |                  |        | (PREADY/PSLVERR)  +---> pslverr       |
                       |                  |        +--+-------------+--+                   |
                       |                  |           | transfer_ok/err                    |
                       |                  v           v                                    |
  pwdata ------------->|------------>+----+-----------+----+                               |
                       |             |    apb_reg_bank     +------------------------------>+ irq_o
                       |             | (CTRL/STAT/INT/DATA)|                               |
                       |             +----------+----------+                               |
                       |                        | reg_bank_flat                            |
                       |                        v                                          |
                       |             +----------+----------+                               |
                       |             |    apb_rdata_mux    +------------------------------>+ prdata
                       |             +---------------------+                               |
                       +-------------------------------------------------------------------+
```

---

## 3. AMBA APB4 Timing Diagrams

### 3.1 Zero-Wait Write Followed by Back-to-Back Read (`WAIT_STATES=0, WAIT_CFG=0`)

```text
Cycle      |  T0  |  T1  |  T2  |  T3  |  T4  |  T5  |
           | IDLE |SETUP |ACCESS|SETUP |ACCESS| IDLE |
PCLK       |_/‾‾\_|_/‾‾\_|_/‾‾\_|_/‾‾\_|_/‾‾\_|_/‾‾\_|
PSEL       |______/‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾\______|
PENABLE    |_____________/‾‾‾‾‾‾\______/‾‾‾‾‾‾\______|
PWRITE     |______/‾‾‾‾‾‾‾‾‾‾‾‾‾\____________________|
PADDR      |------<  DATA0 (0x10)  ><  DATA0 (0x10)  >
PWDATA     |------<   0xDEAD_BEEF  >-----------------|
PSTRB      |______/‾‾‾‾‾4'b1111‾‾‾‾\_________________|
PREADY     |‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾|
PRDATA     |---------------------------< 0xDEAD_BEEF >
PSLVERR    |_________________________________________|
                    ^ Write commits here  ^ Read sampled here
```

### 3.2 Multi-Cycle Wait-State Read (`eff_wait_cycles = 2`)

```text
Cycle      |  T0  |  T1  |  T2  |  T3  |  T4  |  T5  |
           | IDLE |SETUP |WAIT0 |WAIT1 |ACCESS| IDLE |
PCLK       |_/‾‾\_|_/‾‾\_|_/‾‾\_|_/‾‾\_|_/‾‾\_|_/‾‾\_|
PSEL       |______/‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾\______|
PENABLE    |_____________/‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾\______|
PWRITE     |_________________________________________|
PADDR      |------<        DATA1 (0x14)        >-----|
wait_cnt_q |  0   |  0   |  0   |  1   |  2   |  0   |
PREADY     |‾‾‾‾‾‾‾‾‾‾‾‾‾\_____________/‾‾‾‾‾‾‾‾‾‾‾‾‾|
PRDATA     |-------------<     0x5A00_0002     >-----|
PSLVERR    |_________________________________________|
                                        ^ Transfer completes on T4 posedge
```

### 3.3 Error Response (`PSLVERR` Strictly Gated to Final ACCESS Cycle)

```text
Cycle      |  T0  |  T1  |  T2  |  T3  |  T4  |
           | IDLE |SETUP |WAIT0 |ACCESS| IDLE |
PCLK       |_/‾‾\_|_/‾‾\_|_/‾‾\_|_/‾‾\_|_/‾‾\_|
PSEL       |______/‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾\______|
PENABLE    |_____________/‾‾‾‾‾‾‾‾‾‾‾‾‾\______|
PADDR      |------<  0x20 (OOB) >-------------|
PREADY     |‾‾‾‾‾‾‾‾‾‾‾‾‾\______/‾‾‾‾‾‾‾‾‾‾‾‾‾|
PSLVERR    |____________________/‾‾‾‾‾‾\______|
PRDATA     |-------------<   0x0000_0000  >---|
```

---

## 4. Register Map (`DATA_WIDTH = 32`, `NUM_REGS = 8`)

| Index | Byte Offset | Name | Access | Reset Value | Bit Fields |
|------:|-------------|------|--------|-------------|------------|
| 0 | `0x00` | `CTRL` | RW | `0x0000_0001` | `[0]` `EN` (enable events), `[1]` `PRIV_ONLY`, `[2]` `SEC_ONLY`, `[3]` reserved (0), `[7:4]` `WAIT_CFG` (0–15 runtime wait cycles), `[31:8]` reserved (0) |
| 1 | `0x04` | `STATUS` | RO | `0x0000_0000` | `[0]` `BUSY` (live `PSEL`), `[1]` `LAST_ERR` (sticky, cleared via `INT_STATUS[0]`), `[7:2]` reserved, `[15:8]` `TXN_CNT` (valid transfers), `[23:16]` `ERR_CNT` (error transfers) |
| 2 | `0x08` | `INT_EN` | RW | `0x0000_0000` | `[0]` `ERR_IRQ_EN`, `[1]` `WR_IRQ_EN`, `[2]` `RD_IRQ_EN` |
| 3 | `0x0C` | `INT_STATUS` | W1C | `0x0000_0000` | `[0]` `ERR_IRQ`, `[1]` `WR_IRQ`, `[2]` `RD_IRQ` (Write-1-to-Clear; HW set takes priority over simultaneous SW clear) |
| 4 | `0x10` | `DATA0` | RW | `0x0000_0000` | Full 32-bit byte-strobed scratchpad register |
| 5 | `0x14` | `DATA1` | RW | `0x0000_0000` | Full 32-bit byte-strobed scratchpad register |
| 6 | `0x18` | `DATA2` | RW | `0x0000_0000` | Full 32-bit byte-strobed scratchpad register |
| 7 | `0x1C` | `PERIPH_ID` | RO | `0xA4B0_0100` | Constant hardware identification & revision (`PERIPH_ID` parameter) |

> When `NUM_REGS` is increased (e.g., `NUM_REGS = 16`), general-purpose `DATA` registers automatically scale from index `4` through `NUM_REGS - 2`, and `PERIPH_ID` resides at `(NUM_REGS - 1) * (DATA_WIDTH / 8)`.

---

## 5. Module-by-Module Descriptions

| Module | File | Responsibility |
|--------|------|----------------|
| **APB Slave Interface** | `rtl/apb_slave_if.sv` | Tracks APB4 `IDLE`/`SETUP`/`ACCESS` phases and manages the 5-bit wait-state counter (`WAIT_STATES + CTRL.WAIT_CFG`). Resets wait counter cleanly on handshake completion so back-to-back transfers incur zero bubbles. |
| **Address Decoder** | `rtl/apb_addr_decoder.sv` | Extracts word address, checks byte-alignment (`paddr[BYTE_OFFSET-1:0] == 0`), validates `word_addr < NUM_REGS`, clamps index for safe muxing, and decodes RO/W1C/CTRL attributes. |
| **Write Control Logic** | `rtl/apb_write_ctrl.sv` | Validates APB4 `PPROT` permissions and Read-Only protection, gates `PSTRB` byte enables, and generates glitch-free one-hot register write enables (`reg_wr_en_o`) and W1C pulse (`w1c_wr_en_o`). |
| **Response Generator** | `rtl/apb_resp_gen.sv` | Aggregates all error flags (`align`, `oob`, `ro_write`, `prot`), drives `PREADY`, generates single-cycle `transfer_ok`/`transfer_err` strobes, and strictly gates `PSLVERR` to `PSEL && PENABLE && PREADY`. |
| **Register Bank** | `rtl/apb_reg_bank.sv` | Synchronous register file with async active-low reset, per-byte-lane `PSTRB` updates, live `STATUS` counters, W1C `INT_STATUS` with HW-set priority, and level-sensitive `irq_o`. |
| **Read Data Mux** | `rtl/apb_rdata_mux.sv` | Latch-free combinational multiplexer selecting the decoded register word and zero-masking `PRDATA` during idle, write, or error transfers. |
| **Top-Level Controller** | `rtl/apb_peripheral_top.sv` | Parameterized integration wrapper exposing standard AMBA APB4 slave signals plus `irq_o`. |
