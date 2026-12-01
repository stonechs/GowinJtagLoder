# GoWinJtagLoader v0.0.1

- Initial standalone project copied from FPGASERV v0.0.55.
- Includes PHY-independent USER1 loader RTL, Gowin `GW_JTAG` adapter, Tang Nano 4K/SERV example, FuseSoC core metadata, board build and test scripts, PC D2XX/MPSSE CLI, sample firmware, and project documentation.
- Includes SERV/servile source needed by the checked-in system simulation and Tang Nano 4K target.
- Local-copy validation: CLI tests 5/5; USER1 scan/HOLD/RAM continuation simulation PASS; RAM readback simulation PASS; SERV W=1/RVC system simulation PASS; Icarus example elaboration PASS; FuseSoC Tang Nano 4K setup PASS.
- Gowin synthesis/P&R and board programming were not rerun in this standalone directory.
