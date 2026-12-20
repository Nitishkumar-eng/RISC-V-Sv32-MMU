# RISC-V memory management unit · Sv32

[![Sv32 MMU](https://github.com/Nitishkumar-eng/RISC-V-Sv32-MMU/actions/workflows/sv32.yml/badge.svg)](https://github.com/Nitishkumar-eng/RISC-V-Sv32-MMU/actions/workflows/sv32.yml) [![MIT](https://img.shields.io/badge/license-MIT-087f70)](LICENSE)

**29,772 checked requests · Five TLB sizes · 34-bit physical addresses**

A blocking SystemVerilog MMU translates a single stream of RV32 instruction fetches, loads and stores. The hardware walker reads up to two page-table entries (PTEs) per miss. A fully associative translation lookaside buffer (TLB) caches successful translations and rechecks permissions on every hit.

[RTL](rtl/sv32_mmu.sv) · [Python model](tb/model.py) · [Testbench](tb/test.sv) · [Measured results](reports/results.txt) · [Reproduce](#reproduce)

## Architecture

```mermaid
flowchart TD
    A["VA, satp, access and privilege"] --> B{"Bare or M mode?"}
    B -->|Yes| Z["Zero extend"]
    B -->|No| T{"TLB lookup"}
    T -->|Miss| R["Root PTE at VPN1"]
    R -->|Pointer| C["Child PTE at VPN0"]
    R -->|4 MiB leaf| P["Check alignment and permissions"]
    C -->|4 KiB leaf| P
    T -->|Hit| P
    P -->|Successful walk| F["Round-robin fill"]
    F -.-> T
    P --> D["Physical address or fault"]
    R -->|Invalid or bus error| D
    C -->|Invalid or bus error| D
    Z --> O["Held response"]
    D --> O
```

The root base comes from `satp[21:0]`. Each level uses a ten-bit index scaled by four bytes. A 4 KiB translation preserves 12 address bits. A 4 MiB translation preserves 22 bits and requires the low ten physical page number bits in the leaf to be zero. The TLB matches the virtual page and nine-bit ASID, with global mappings inherited from either level. Replacement advances only on a successful fill.

## A cached translation can still fault

![Two-level walk followed by a load hit and a denied load hit](reports/wave.svg)

The first supervisor load reads the root and child entries at cycles 4 and 6. The same page hits at cycle 9. A user load hits the same entry at cycle 12 but fails its privilege check with cause 13. The response stays stable through cycle 14. [Rising-edge samples](reports/sample.csv)

## Capacity experiment

The last 256 loads visit eight distinct 4 KiB pages in circular order, starting with an empty TLB. Each miss requires two successful reads. Hit rates and PTE reads below refer only to that trace. The request column includes the entire regression, including a variable-length eviction test.

| TLB entries | Checked requests | Loop hits | Loop hit rate | Loop PTE reads | Generic cells |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 5,949 | 0 | 0% | 512 | 702 |
| 3 | 5,951 | 0 | 0% | 512 | 1,044 |
| 4 | 5,952 | 0 | 0% | 512 | 1,204 |
| 8 | 5,956 | 248 | 96.875% | 16 | 1,870 |
| 16 | 5,964 | 248 | 96.875% | 16 | 3,166 |

Eight entries hold the working set after eight compulsory misses. Doubling capacity adds 1,296 generic cells with no additional hits on this trace. A different access pattern can change the trade-off. The counts come from Yosys `synth -noabc` and do not predict physical area or frequency.

## Integration contract

- Use one clock. Assert active-high synchronous reset across a rising edge before traffic. Reset cancels outstanding work. Accept a request when `req_valid && req_ready`. Keep request fields stable until acceptance.
- Encode `access_type` as 0 fetch, 1 load or 2 store. Supply effective `privilege` as 0 user, 1 supervisor or 3 machine. The caller resolves MPRV and supplies SUM and MXR. Other encodings are outside the interface contract.
- Each `pte_valid && pte_ready` completes a physical 32-bit read on that edge. Supply the data or assert `pte_error` then. Do not translate walker reads recursively. Adapt split request and response buses so ready means completion.
- Sample `pa`, `cause` and `tlb_hit` only with `resp_valid`. Consume with `resp_ready`. Cause 0 indicates success. Page faults use 12/13/15 and walker access faults use 1/5/7 for fetch/load/store. Suppress the original memory operation on any fault. Retain the original virtual address externally for trap reporting.
- For a full fence, drain the outstanding translation, complete earlier PTE writes, then assert `flush` for one idle rising edge. Flush wins over a new request and clears all entries including global mappings. Busy cycles ignore flush. Flush before reusing an ASID for a new address space or changing cached mappings.
- Software maintains accessed and dirty bits. A clear A bit or a write with D clear raises a page fault. No hardware PTE writes are issued.

This is standalone translation IP. Integrating it into the three-stage processor requires fetch stalls, instruction/data arbitration, privilege CSRs, precise trap handling and physical memory protection checks. The module does not implement those functions, selective fences, page-crossing access splitting or Linux boot. See the [RISC-V privileged architecture, Sv32](https://docs.riscv.org/reference/isa/priv/supervisor.html).

## Reproduce

From the project directory containing this README on Debian trixie run

```bash
apt-get install -y make python3 iverilog yosys=0.52-2
make check
gtkwave build/mmu.vcd  # optional, install GTKWave separately
```

The Python model emits memory responses, exact expected walker addresses, hit flags, translated addresses and fault codes. The testbench changes inputs after acceptance, injects memory delays and response stalls, and checks each transaction. Directed tests cover permissions, ASID isolation, global mappings, eviction, stale entries, flush, bypass and bus failures. The sweep iterates all 256 low flag bytes for each access type at each level. Four fixed seeds generate additional randomized mappings and repeated accesses.

`make check` compares the complete numerical summary and waveform against the archive. Use `make measure SIZES="4 8"` to run a subset without comparing against the five-size baseline. The eight-entry run produces the full VCD. Simulation does not establish formal or ISA compliance.
