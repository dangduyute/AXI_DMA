# Mini DMA AXI – RTL Design, Testbench & C Program

This project implements a **Mini Direct Memory Access (DMA) controller** using **Verilog RTL**, combined with a **Linux userspace C program** for software control.  
The DMA is configured through an **AXI4-Lite slave interface** and performs memory-to-memory data transfers via an **AXI master interface**.

A **SystemVerilog testbench** is provided to verify the RTL design, and a **C program** demonstrates how the DMA can be controlled from software using memory-mapped I/O.

This project is intended for **FPGA / front-end VLSI learning**, with emphasis on **HW/SW co-design**, AXI protocol, and RTL verification.

---

## 1. RTL Design

The RTL implementation is written in **synthesizable Verilog** and divided into modular components.

### 1.1 Top-Level Module
The top-level module integrates:
- AXI4-Lite slave (control path)
- AXI master interface (data path)
- DMA core logic

It connects software-visible registers to the DMA datapath and exposes status information.

---

### 1.2 AXI4-Lite Slave Interface
The AXI4-Lite slave module provides a **memory-mapped register interface** for software control.

Main registers:
- **CONTROL**: start and reset control
- **SRC_ADDR**: source physical address
- **DST_ADDR**: destination physical address
- **LEN**: transfer length (number of words)
- **STATUS**: busy, done, and error flags

The interface follows the AXI4-Lite protocol with independent read and write channels.

---

### 1.3 DMA Core
The DMA core implements the main **control finite state machine (FSM)**.

Responsibilities:
- Manage the DMA transfer sequence
- Generate read/write control signals
- Track remaining transfer length
- Signal completion or error conditions

Each data word is transferred using a **read-then-write** operation.

---

### 1.4 AXI Master Interface
The AXI master module performs **data movement transactions**.

Functions include:
- Issuing AXI read transactions to the source address
- Issuing AXI write transactions to the destination address
- Handling AXI handshaking and response signals

This allows the DMA to access BRAM or external memory during simulation or deployment.

---

## 2. Testbench (RTL Verification)

The verification environment is implemented in **SystemVerilog**.

### 2.1 Verification Goals
The testbench is designed to:
- Emulate software programming the DMA registers
- Verify correct memory-to-memory transfers
- Detect FSM, protocol, and data-path errors

---

### 2.2 Testbench Features
- Clock and reset generation
- AXI4-Lite register write/read stimulus
- Simple memory (BRAM) model
- Data integrity checking between source and destination

---

### 2.3 Test Scenarios
- Single transfer with small data size
- Multi-word transfer
- Back-to-back DMA operations
- Reset during an active transfer
- Verification of STATUS flags

For each test, destination memory contents are compared against source memory.

---

## 3. Software Control (C Program)

A **Linux userspace C program** is provided to demonstrate how the DMA can be controlled from software.

### 3.1 Purpose
The C program acts as a **software driver prototype**, allowing:
- Programming DMA registers
- Starting DMA transfers
- Polling DMA status
- Verifying transferred data in memory

This demonstrates **HW/SW co-design** without relying on a full kernel driver.

---

### 3.2 Software Technique
The program uses:
- `/dev/mem` to access physical memory
- `mmap()` for memory-mapped I/O
- Direct register access to the AXI4-Lite DMA registers

Key steps performed by the program:
1. Map DMA register space
2. Map source and destination memory regions
3. Initialize source data
4. Program SRC, DST, and LEN registers
5. Start DMA transfer
6. Poll STATUS register until DONE
7. Verify destination data

---

### 3.3 Notes and Limitations
- Requires **root privileges** due to `/dev/mem`
- Physical base addresses must match the FPGA address map
- Intended for demonstration and testing purposes, not production use

---
