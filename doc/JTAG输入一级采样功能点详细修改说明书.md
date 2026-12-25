# JTAG 输入一级采样功能点详细修改说明书

目标版本 v0.0.7，基线 v0.0.6（`8439a39`）。

将默认同步桥的 TCK、TDI、Capture/Shift、Update、USER1、USER2 各由两级采样改为一级。保留 TCK 历史寄存器用于边沿检测。预计减少 6 FF，实际 LUT 和 FF 以 Gowin 报告为准。

一级采样增加亚稳态传播风险。多信号采样一致性依赖 JTAG 相对时序与系统时钟裕量。数字仿真和 STA 无法证明亚稳态可靠性。异步备选 IP、RAM 控制器和主机协议保持原样。

使用 27 MHz 系统时钟、1 MHz 标称 TCK，运行 USER2 8/33 位定向仿真、合法 Capture 边界和 CLI 测试，完成 Gowin 综合与 P&R。单板验证另行执行。

## 验证结果

同步桥本层由 69 LUT、62 FF 变为 69 LUT、56 FF。含 RAM 控制器的 loader 为 122 LUT、78 FF。整机 P&R 为 557 LUT、62 ALU、347 FF、9 BSRAM。系统时钟 Fmax 为 48.247 MHz，满足 27 MHz 目标。

USER2 8/33 位定向 Verilator 均通过，两个宽度各运行 74 个 Capture 延迟和末位撤销组合，共 148/148 通过。CLI 5/5 通过。Gowin 综合和 P&R 通过。位流 SHA-256 为 `899CDA2EE6A85F7930DCB6794F0346B9909891DBEA22F6B717CA9596EA3EED02`。本版本尚未上板。
