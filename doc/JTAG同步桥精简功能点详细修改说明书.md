# JTAG 同步桥精简功能点详细修改说明书

2026-12-25，目标版本 v0.0.6。基线为 v0.0.5（`d08582b`），修改前标签为 `pre-sync-bridge-v0.0.6`。

## 范围与基线

优化 `SRC/jtag_user1_word_loader_sync_ip.v`。保持 GW_JTAG 接口、六路异步输入各自的两级同步、TCK 历史采样、USER1 33 位格式和 USER2 配置范围。保留单缓冲、忙时丢新帧、HOLD 清错、读 Capture 后地址递增和 33 位调试。RAM 控制器、异步备选实现、CLI 和时钟约束不变。

默认配置为 27 MHz 系统时钟、标称 1 MHz TCK、SERV_WIDTH=4、USER2=8、word 地址 16 位，关闭 CSR、压缩和调试。综合报告中同步桥本层为 73 LUT、65 FF，含 RAM 控制器为 127 LUT、87 FF。整机 P&R 为 561 LUT、62 ALU、356 FF、9 BSRAM。

## 数据和控制

1. 用提交脉冲与 RAM 请求的实际占用表示 BUSY，删除独立的置位、延迟释放和重复提交判断。Update 仅在已完成帧的下降事件产生一个系统周期的提交脉冲。连续下降事件之间必经上升事件，不可能重复消费同一个脉冲。ACK/ERR 消费后允许释放，错误状态须能被主机读到。
2. 统一 USER1 的 Capture 许可与读地址消费条件。空闲时若首次观察到 Capture 已忙，立即进入丢帧状态并置 OVERFLOW。即使 ACK 在本帧首次下降事件前到达，也不能重新接纳该帧。整个请求期间禁止 RAM 输出覆盖 token。允许的 Capture 在物理下降沿前准备 TDO，首个同步下降事件再消费地址。保持上升事件右移、下降事件接收 TDI、最后下降事件进入完成态，禁止用 Update 门控末位移位。
3. USER2 为只读状态链。每帧一次性锁存，后续上升事件移入零，使非调试版 bit 7 及以上的常零位可裁剪。保留配置长度内的全部输出和调试信息。超出帧宽的移位返回零，不提供 TDI 回环。USER1 忙时仍能单独读取 USER2。

## 验证

- 先在原 RTL 上让等待 ACK 的写请求看到与写数据不同的 RAM 读口值，逐拍检查 CYC、地址、方向、选通、写数据和 token。覆盖 ACK 在丢弃帧内释放、ERR、HOLD 清错、RESUME 重试，检查读回、状态快照和末位。
- 跑 USER2 8/33 位定向 Verilator、合法 Capture 延迟和撤销边界、CLI 离线回归。人为延迟至 Update 后撤销的 mode 2 只作故障注入，不改变硬件边界。
- 按基线配置重新运行 Gowin 综合及 P&R，分别核对同步桥本层、RAM 控制器、整机和时序。检查位流、工程引用和源码归档。板级编程另行授权。

## 提交路径进一步精简

首轮保留寄存后的 `token_valid`，同步桥为 73 LUT、63 FF。下一步直接用两级同步之后的 TCK 下降事件、USER1 选择、Update 和 COMPLETE 解码出一个系统周期的 `token_valid`。模式、调试翻转和 RAM 控制器在同一系统沿消费，减少一个提交寄存器及一拍延时。提交条件只依赖系统域寄存器，不能由原始异步信号直接驱动。RAM 的挂起标志继续接管多拍请求，ACK 和 ERR 仍只在挂起后消费。

逐拍检查每个正常扫描恰好提交一次、丢弃扫描零提交、提交对齐完成态的 Update 下降事件。检查地址错误在 BUSY 释放时已可见，并比较 P&R 时序，避免把省下的寄存器换成不满足目标频率的组合路径。

直接提交首版的桥本层为 75 LUT、62 FF。继续将 USER1 数据通路和状态转移分开。低 32 位只在允许 Capture 或上升移位时写入，最高位只需在 Capture 时清零、在移位期间的下降事件接收 TDI。前一位 TDI 已在上升事件送入 bit 31，无须同时清零 bit 32。忙时丢弃状态保持到 Update 或 USER1 退出，整帧只产生一次溢出事件。

## 最终构建

使用 `script/build_tangnano4k_jtag_word_loader.ps1 -SourceWorkDir build/award-winning_serv_servant_1.4.0/tangnano4k -OutputDir build/v006_split/tangnano4k`，其余均取默认值。Gowin Education V1.9.11.03 的两版工程均有 38 个输入文件，逐文件比对只有同步桥 RTL 不同。

| 统计范围 | v0.0.5 LUT / FF | v0.0.6 LUT / FF |
|---|---:|---:|
| 综合，系统时钟同步桥本层 | 73 / 65 | 69 / 62 |
| 综合，RAM 控制器 | 54 / 22 | 53 / 22 |
| 综合，jtag_loader 累计 | 127 / 87 | 122 / 84 |
| 整机 P&R | 561 / 356 | 557 / 353 |

默认桥内 62 FF 可按 RTL 核对为输入同步与边沿历史 13、USER1 数据 33、扫描状态 2、USER2 有效数据 7 和帧标志 1、模式与错误 6。移除的三个 FF 对应独立 BUSY、注册的 token_valid 和 USER2 常零最高位。RAM 控制器源码未改动，其 LUT 差异来自综合映射。整机两版均为 62 ALU、9 BSRAM。

系统时钟 Fmax 从 49.676 MHz 变为 47.640 MHz，满足 27 MHz。最终报告中最小 setup 余量 12.135 ns、hold 余量 0.595 ns，未报告违规。TCK 为异步采样输入，工具未给出独立的 TCK Fmax。此结果不保证引脚 TDO 采样裕量，尚未上板。警告与基线同类，均在 SERV 源码中。

位流 `release/v0.0.6/project.fs` 的 SHA-256 为 `6AFA43EF7E86EA5A82BC49299DBA36EAA20B38914CCB7684A7B81073206E6E64`。

## 验证记录

在 Verilator 5.055 devel、WinLibs g++ 16.2.0 环境中，用 `script/test_jtag_user1_word_loader_sync.ps1` 分别指定 `-User2ScanWidth 8` 和 `-User2ScanWidth 33`。定向测试均通过，见 `build/v006_final8/test.log` 和 `build/v006_final33/test.log`。CLI 离线测试 5/5 通过。

原版可复现等待 ACK 期间的数据覆盖，详见 [故障记录](known_failures.md)。新版在读口与写入数据不同时保持请求稳定，若 ACK 在 Capture 后 200 ns 放开，仍丢弃该 RESUME。仿真同时检查了正常扫描提交一次、丢弃扫描零提交、读地址只在 Capture 消费一次、ERR 不递增地址、未对齐地址报错、HOLD 清错与 RESUME 重试。

两个宽度各复用本轮生成的仿真程序，组合 `+capture_delay_ns=1..37` 和 `+deassert_mode=0,1`，共 148/148 通过。两份汇总位于对应测试目录的 `matrix/summary.csv`。本轮仅执行仿真、离线测试及 FPGA 构建，未进行板级编程。
