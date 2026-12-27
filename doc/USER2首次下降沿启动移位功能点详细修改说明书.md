# USER2 首次下降沿启动移位功能点详细修改说明书

2026-12-26，目标版本 v0.0.8。基线 v0.0.7，修改前标签 `pre-user2-first-fall-v0.0.8` 对应 `2b891f4`。

## 原因与目标

在同步桥中，USER2 首次看到扫描窗口 CS 有效时锁存状态。旧逻辑从下一系统周期开始允许 TCK 上升事件右移。如果 CS 比进入 Shift-DR 的 TCK 上升先被采到，进入 Shift-DR 就会多移一次，首个下降沿送出 bit 1，丢失 bit 0 的 OVERFLOW。相同条件下，USER1 在首个下降事件才进入 SCAN_SHIFT，保留了首位。详见[时序评估](高云GW_JTAG用户接口时序说明与同步设计评估.md)。

## 设计

1. 两条链使用同一 TCK 采样器和 `scan_phase`。USER2 继续使用 `user2_active_sys` 检出窗口开始，仅装载一次。即使在第一个下降沿之前 RAM 收到 ACK，整帧状态仍对应原快照。
2. USER2 选中且 CS 有效时，在首个同步下降事件进入 `SCAN_SHIFT`。后续仅在该阶段、USER2 窗口有效且检测到上升事件时右移补零。CS 撤销后的下降事件或 Update 使 USER2 退出移位。USER2 无需接收 TDI 或提交 token。
3. 保持 USER1 逻辑优先级、末位采样、忙时拒绝、读地址消费和 Update 提交条件。两链选择互斥。保留 8～33 位配置与 33 位调试数据。目标是不新增寄存器。
4. 不改异步备选、RAM 控制器、CLI 和输入同步级数。仍要求连续扫描，不扩展 Pause-DR 续传。

## 验证计划

- 在原版上复现首位提前移位。在新版对比 CS 同拍、提前和滞后三种情况，检查首位与完整移出值。
- 使用 Verilator 验证 8 位和 33 位配置，覆盖 OVERFLOW=1、捕获后首个下降沿前释放 ACK、快照保持、再次捕获、USER1 读写及忙时拒绝。运行两个位宽各 74 项合法边界组合和 CLI 离线测试。
- 用 27 MHz 系统时钟、标称 1 MHz TCK、SERV 宽度 4、USER2 宽度 8、字地址 16 位、关闭 CSR、压缩和调试，比较 Gowin 综合层次、整机 P&R 和时序。单板验证另行进行。

## 2026-12-27 验证记录

新增的定向用例在进入 Shift 的 TCK 上升前 40 ns 拉高 CS，确保 27 MHz 系统至少提前一拍看见窗口。该偏斜用于稳定复现跨拍，不能当作器件实际延时。在旧 RTL 上，8 位、33 位配置均报首位期望 1、实际 0。新版两个位宽的 Icarus 仿真均通过。另在捕获后、第一次下降沿前释放 ACK，检查本次字中 BUSY 仍为 1，下一次捕获已变为 0。

沿用原始 2 ns 偏斜对比，分别将 CS 与 TCK 上升安排在同一系统沿前、分居沿前和沿后、交换两者顺序。两条链共 6 组均正确输出 bit 0 和 bit 1。已有 USER1 连续 33 位探针波形的 48 帧 × 4 相位回放全部通过。

Icarus 另以 `+deassert_mode=1` 单独编译运行 9～32 位配置，24/24 全部通过。连同 8 位普通模式和 33 位调试模式，覆盖了 8～33 位的每个宽度。

Verilator 5.055 与 WinLibs g++ 16.2.0 的 8 位、33 位定向测试均通过。两个位宽各测试 1～37 ns 捕获延迟与两种末位撤销时点（`capture_late=1`、`capture_before=0`、`deassert_mode=0/1`），共 148/148 通过。摘要位于 `build/v008_test8/boundary-summary.txt` 和 `build/v008_test33/boundary-summary.txt`。CLI 离线回归 5/5 通过。

在工程根目录运行以下命令可复查首位、完整回读和 ACK 期间的状态快照。

```powershell
foreach ($width in 8,33) {
    .\script\test_jtag_user1_word_loader_sync.ps1 -User2ScanWidth $width -OutputDir "build\v008_test$width"
}
```

| 项目 | v0.0.7 | v0.0.8 | 变化 |
|---|---:|---:|---:|
| 同步桥本层，综合 LUT / FF | 69 / 56 | 71 / 56 | +2 / 0 |
| RAM 控制器，综合 LUT / FF | 53 / 22 | 57 / 22 | +4 / 0 |
| loader 合计，综合 LUT / FF | 122 / 78 | 128 / 78 | +6 / 0 |
| 整机 P&R LUT / FF | 557 / 347 | 562 / 347 | +5 / 0 |
| 整机 P&R ALU / BSRAM | 62 / 9 | 62 / 9 | 0 / 0 |
| 系统时钟 Fmax | 48.247 MHz | 51.977 MHz | 均满足 27 MHz |

逐文件比较两版交付工程的 `src/`，仅同步桥 RTL 变化。RAM 控制器源码相同，表中列出 Gowin 综合后报告的层次归属，不能把这 4 个 LUT 归为新增 RAM 功能。Gowin Education V1.9.11.03 的时序报告显示 setup 和 hold 违规端点均为零，未给出 JTAG TCK 的 Fmax。同步采样仍需单独评估亚稳态风险。

构建目录为 `build/v008_sync/tangnano4k/`。交付工程的 38 条文件引用均有效。位流 SHA-256 为 `A86CE64BBB10E4054A51D079A88221649C9F0191C23E847DBA50933CC481DECA`。尚未上板。
