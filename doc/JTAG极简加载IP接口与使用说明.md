# JTAG 极简 RAM 加载 IP 接口与使用说明

- 2026-12-29 更新至 v0.0.15，采样时序详见[高云 GW_JTAG 用户接口时序说明与同步设计评估](高云GW_JTAG用户接口时序说明与同步设计评估.md)。
- 状态：接口说明与可复用 RTL 已整理；以文末验证记录为准，不代表任意 FPGA PHY 或 Wishbone 从设备均已实板验证。
- 适用实现：USER1 ver1 和 ver2 扫描协议、32-bit Wishbone-like 单字 RAM 访问、USER2 8-bit 状态字。

## 1. 文件与层次

| 文件 | 职责 | 是否依赖 Gowin 原语 |
|---|---|---|
| `SRC/Async/jtag_user1_word_loader_core.v` | USER1/USER2 扫描寄存器、TCK 与系统时钟间单 token 握手、命令模式和状态 | 否 |
| `SRC/jtag_user1_word_loader_ram.v` | 解码 token、24-bit byte 地址、32-bit RAM Wishbone-like 读写、地址累加及错误输出 | 否 |
| `SRC/Async/jtag_user1_word_loader_ip.v` | 将扫描 core 与 RAM controller 合成一个可复用模块 | 否 |
| `SRC/jtag_user1_word_loader_sync_ip.v` | 默认同步桥，在系统域采样 TCK 和用户端口，处理 USER1/USER2 及 RAM 控制 | 否 |
| `SRC/gw_jtag_user1_word_loader.v` | `GW_JTAG` 适配层，默认选择同步桥，异步备选分支使用 8 级 TCK LUT 延迟 | 是 |
| `SRC/servant_tangnano4k_word_loader.v` | Tang Nano 4K 示例集成：时钟/复位、SERV hold、RAM 共享和 Gowin 适配 | 是 |
| `examples/jtag_user1_word_loader_ip_example.v` | 无厂商依赖的最小封装示例：TAP、RAM master 和 SERV reset 接线 | 否 |
| `script/tangnano4k_jtag_word_loader.py` | FTDI D2XX/MPSSE 主机端 `.bin` 加载、读回比较及状态检查 | 否（主机运行需 D2XX） |

通用逻辑的 FuseSoC core 是根目录 `jtag_user1_word_loader.core`，top 为 `jtag_user1_word_loader_ip`。Gowin 板级工程仍由 `3party/servant.core` 的 `tangnano4k_word_loader` target 生成。

## 2. 通用 RTL 接口

通用异步示例顶层为 `jtag_user1_word_loader_ip #(.MEM_BYTES(16384))`。高云板级默认使用 `jtag_user1_word_loader_sync_ip`。下表标出两者的时序差别。

### JTAG 扫描侧

| 端口 | 方向 | 含义 |
|---|---|---|
| `i_jtag_tck` | in | JTAG DR 移位时钟；由 PHY 输出 |
| `i_jtag_tdi` | in | 当前 DR 扫描输入位 |
| `i_jtag_capture_shift` | in | 扫描窗口，配合 USER1/USER2 选择使用。高云 USER1 实测在进入 Shift-DR 时拉高，离开时拉低，末位仍有效 |
| `i_jtag_update` | in | USER1/USER2 被选中且 TAP 处于 Update-DR 时有效；完整 USER1 token 在此提交 |
| `i_jtag_user1` | in | 当前 IR 选择 USER1（Gowin实现值 `0x42`） |
| `i_jtag_user2` | in | 当前 IR 选择 USER2（Gowin实现值 `0x43`） |
| `o_jtag_tdo` | out | 当前扫描链移出位；USER1 回传 RAM 数据，USER2 回传状态 |

`capture_shift` 与 `update` 应反映 TAP 的 DR 状态限定信号，而不是将 TCK/TMS 原始引脚直接代替。通用顶层不含 TAP 状态机、IR 解码、引脚缓冲或电平转换；其他厂商 PHY 必须提供等价信号，并验证采样边沿、Capture/Shift/Update 时序以及 TDO 建立时间。

### 系统与 RAM 主设备侧

| 端口 | 方向 | 含义 |
|---|---|---|
| `i_sys_clk` | in | 加载控制器与系统逻辑使用的时钟 |
| `i_rst` | in | 系统时钟域复位，高有效；同时复位扫描控制状态 |
| `o_wb_adr[31:0]` | out | 32-bit 字节地址；高 8 位固定为 0，低 24 位来自 `SET_ADDR`/地址累加器 |
| `o_wb_dat[31:0]` | out | 写数据；数据 token 原样作为完整 word |
| `o_wb_sel[3:0]` | out | 固定 `4'b1111`，每次访问完整 32-bit word |
| `o_wb_we` | out | 1 为写，0 为读 |
| `o_wb_cyc` | out | 当前单字访问请求；地址、方向、写数据在请求完成前保持稳定 |
| `i_wb_rdt[31:0]` | in | 同步版直接从 RAM 输出装载扫描字，数据须稳定到下一次被接受的 USER1 捕获完成。异步示例在读 ACK 时缓存 |
| `i_wb_ack` | in | 当前请求成功完成 |
| `i_wb_error` | in | 当前请求错误完成；优先于 ACK 处理 |
| `o_serv_hold` | out | 高有效 SERV 挂起请求；由系统集成层连接到 CPU reset/enable |
| `o_status[7:0]` | out | 同 USER2 的 8-bit 状态字；用于板级观测或调试 |

该总线是项目内精简的 Wishbone-like master：没有 `STB`/`CTI`/`BTE`，一次只允许一个 word 访问。接普通 Wishbone Classic 从设备时，将 `STB` 接 `CYC`，并确保单个 ACK/ERR 响应有效到控制器采样。控制器只在挂起周期 `wb_cycle_pending` 后采样 ACK/ERR；从设备不要只在 CYC 首次拉高的同一边沿产生一个已经消失的 ACK 脉冲。建议从设备在请求被识别后寄存应答，保持到请求完成。

地址是 24-bit byte address，必须 4-byte 对齐且小于 `MEM_BYTES`。对 16 KiB RAM，合法范围为 `0x000000` 到 `0x003FFC`。每次递增一个 word，对应字节地址加 4。同步版写 ACK 后递增，读 ACK 后先登记待递增，等下一次被接受的 USER1 捕获完成再递增。异步示例读写均在 ACK 后递增。`MEM_BYTES` 应设为正数且不超过 `0x01000000`，并与实际可访问区一致。

### SERV 与 RAM 的集成责任

IP 只输出 `o_serv_hold`，不替集成工程复位 SERV，也不拥有 RAM。集成 top 必须：

1. 用 `o_serv_hold` 阻止 SERV 执行/发出 RAM 请求（本项目示例将其接入 SERV reset）。
2. 在 CPU 与 loader 共享 RAM 时，按 `o_serv_hold` 选择请求源；loader 挂起期间 CPU 不应继续写 RAM。
3. 将 RAM 的读数据、ACK 和错误返回 loader，并避免 CPU 与 loader 同时获准访问。
4. 复位后按产品需求决定 SERV 默认运行还是保持复位。当前 IP 的 `SERV_HOLD` 状态复位为 0，即默认不挂起；主机须显式发送 `HOLD_SERV` 后装载。

### 最小实例化示例

可直接参考 [`examples/jtag_user1_word_loader_ip_example.v`](../examples/jtag_user1_word_loader_ip_example.v)。该模块不实现具体 TAP 或 RAM，只展示通用 IP 的端口映射，并演示将 `o_serv_hold` 合并到 SERV reset。SoC 仍需将 `wb_*` 接到真实 RAM/仲裁器，并将 TAP qualifiers 接到所用 PHY；此示例不替代完整板级实现。

典型 SoC 接线的关键部分如下：

```verilog
wire [31:0] loader_adr, loader_dat, loader_rdt;
wire [3:0]  loader_sel;
wire loader_we, loader_cyc, loader_ack, loader_error;
wire serv_hold;
wire [7:0] loader_status;

jtag_user1_word_loader_ip #(.MEM_BYTES(16384)) loader (
    .i_sys_clk(sys_clk), .i_rst(sys_rst),
    .i_jtag_tck(tap_tck), .i_jtag_tdi(tap_tdi),
    .i_jtag_capture_shift(tap_capture_shift), .i_jtag_update(tap_update),
    .i_jtag_user1(tap_user1), .i_jtag_user2(tap_user2),
    .o_jtag_tdo(tap_tdo),
    .o_wb_adr(loader_adr), .o_wb_dat(loader_dat),
    .o_wb_sel(loader_sel), .o_wb_we(loader_we), .o_wb_cyc(loader_cyc),
    .i_wb_rdt(loader_rdt), .i_wb_ack(loader_ack),
    .i_wb_error(loader_error), .o_serv_hold(serv_hold),
    .o_status(loader_status)
);

assign serv_reset = sys_rst | serv_hold;
```

当 `serv_hold=1` 时，RAM mux/仲裁器选择 `loader_*` 请求；否则选择 SERV 请求。更完整的 Tang Nano 4K 示例（包括 Gowin PHY、RAM 和 SERV）见 [`SRC/servant_tangnano4k_word_loader.v`](../SRC/servant_tangnano4k_word_loader.v)。

## 3. USER1 扫描协议

主机与 FPGA 必须选用相同的协议和扫描长度，最低位先传。v0.0.15 起，Tang Nano 4K 顶层、Gowin 同步前端、同步 IP、构建脚本和主机默认使用 ver2、33 位。字地址默认 16 位，构建时可用 `-JtagWordAddrWidth 22` 指定 22 位。异步 IP 和独立 RAM 控制器保留协议 1 默认值，同步 IP 会显式传递所选协议。详见[默认配置切换说明](ver2默认配置切换功能点详细修改说明书.md)。

### ver1（兼容旧版）

每个 token 是独立的 33-bit DR scan，LSB-first。`bit[32]=1` 表示控制 token，`bit[32]=0` 表示数据 token。控制 token 的 `[31:24]` 为 opcode，`[23:0]` 为参数。

写数据与 TDO 回读数据均在 `[31:0]`。

### ver2（同步桥默认）

同步 IP 参数为 `USER1_PROTOCOL=2`、`USER1_SCAN_WIDTH=N`。N 默认 33，最小 33。N 大于 33 时额外的高位在最后传输，主机发送零、硬件忽略，TDO 在这些位补零。控制、写数据、读回均需连续移完 N 位。

| 帧 | [32:9] | [8:2] | [1] | [0] |
|---|---|---|---|---|
| SET_ADDR | 24 位字节地址 | 忽略 | 1 | 1 |
| 其他命令 | 24 位参数 | 命令编号 | 0 | 1 |
| 写数据或有效 TDO 回读 | 数据 [31:8] | 数据 [7:1] | 数据 [0] | 0 |

控制帧只看 `[1]` 判断 SET_ADDR，主机将此帧的 `[8:2]` 清零。数据帧的 `[1]` 是数据最低位。地址或参数为零时，按下表顺序各控制帧的值为 `0x03`、`0x09`、`0x0D`、`0x11`、`0x15`、`0x19`。回读时，TDO 的 `[0]` 恒为 0，`[32:1]` 为数据。N 为 33 时退出 Shift-DR 的最后一位携带数据最高位，主机必须采样。

#### ver2 地址装载与递增

v0.0.13 将字地址低 5 位同时用于地址、扫描计数和串行进位计数。默认 16 位字地址的装载过程如下。

| 事件 | 低 5 位 | 高 11 位 |
|---|---|---|
| 接收 [0]、[1] | 确认两位都为 1 后装入 7 | 保持 |
| 接收 [2] 至 [15] | 每位加 1，结束时为 21 | 保持 |
| 接收 [16] 至 [26] | 继续计数，回零后停止 | 每个数据下降事件右移一次，TDI 进入最高位 |
| 剩余位和填充 | 保持 0 | 保持 |
| Update-DR | 一次写入扫描寄存器 [15:11] | 保持 |

Update 时仍根据完整 24 位地址检查对齐、宽度与 RAM 容量。若字地址宽度 W≤5，所有有效地址位在 Update 时并行写入。主机始终用同一帧发送 SET_ADDR 和字节地址。扫描中断后须重新发送完整的 SET_ADDR。

写 ACK 或消费预取数据的读 Capture 触发字地址加一。低 5 位未满时只用一拍。由 31 加 1 时低位回零，高位再用 W−5 个系统时钟完成一轮串行加一，期间低位记录旋转次数，结束时恢复为零。例如从字节地址 `0x7C` 前进到 `0x80`，默认额外需要 11 拍，27 MHz 下约 407 ns。若全宽回绕，下一次访问仍被拒绝。W≤5 不进入串行进位。

串行装载或旋转期间 `o_wb_cyc=0`，地址总线可能显示中间值。旋转期间 BUSY 有效，此时新到的 USER1 Capture 会被丢弃并置 OVERFLOW，已捕获的读数据继续正常移出。同步 IP 和主机接口不变。直接例化 RAM 控制器时，ver2 用 `i_addr_start` 指示确认 SET_ADDR 的 bit 1 下降事件，`i_addr_step` 指示该帧从 bit 2 起的各数据下降事件，`i_addr_bit` 为同步 TDI，ver1 将三者接零。详见[串行进位设计](ver2低五位计数复用与高位串行进位功能点详细修改说明书.md)。

### 两版共用的命令行为

| Opcode | 名称 | 行为 |
|---:|---|---|
| `0x01` | `SET_ADDR` | 设置 24 位字节地址，ver1 取 `[23:0]`，ver2 取 `[32:9]` |
| `0x02` | `WRITE` | 进入写数据模式；后续每个数据 token 写一个 32-bit word |
| `0x03` | `READ` | 进入读模式并立即读取当前地址的首个 word |
| `0x04` | `HOLD_SERV` | 挂起 SERV，开始新的装载会话并清除 sticky 错误位 |
| `0x05` | `RESUME_SERV` | 解除挂起；地址从何处执行由系统复位向量/集成决定 |
| `0x06` | `READ_DATA_END` | 结束读模式；此扫描需采样 TDO 以取回预取的末 word |

写入流程：`HOLD_SERV` → `SET_ADDR(start)` → `WRITE` → N 个数据 token。下一控制 token 结束写模式，不需要写结束 token。

读取流程：`SET_ADDR(start)` → `READ` → N−1 个数据 token continuation → `READ_DATA_END`。`READ` 命令触发首读；每个 continuation scan 的 TDO 返回前一个已完成的 word，并在 Update-DR 后启动下一次读；结束扫描返回第 N 个 word。主机应为 continuation 与结束扫描启用 TDO 采样。N 由主机文件长度决定，FPGA 不维护事务长度。

同步实现共用一个 USER1 扫描寄存器保存待处理 token。完整帧在同步后的 Update-DR 下降事件直接提交。首次识别到 USER1 Capture 时若仍忙，硬件保留旧 token，置位 `OVERFLOW` 并丢弃整帧，此时 TDO 无效。即使 ACK 在该帧内到达也不会执行新命令。主机协议不含每 token 等待。当前 CLI 在每次扫描后插入 32 个空闲 TCK。其它主机或更快 TCK 必须重新验证不会造成溢出。

### USER2 状态位

USER2 IR=`0x43`，单次 8-bit DR scan 移出一个完整状态字节，bit 0 先出。状态位不是 IEEE JTAG 标准规定字段，而是本 IP 的协议定义。

| 位 | 字段 | 说明 |
|---:|---|---|
| 0 | `OVERFLOW` | 忙时 token 被丢弃；sticky |
| 1 | `ADDRESS_ERROR` | 地址越界或未对齐；sticky |
| 2 | `WB_ERROR` | RAM 总线返回错误；sticky |
| 3 | `BUSY` | 默认同步实现正在提交 token、等待总线响应、执行高位串行进位或锁存错误 |
| 4 | `SERV_HOLD` | SERV 当前挂起 |
| 5 | `WRITE_MODE` | 当前数据 token 按写处理 |
| 6 | `READ_MODE` | 当前数据 token 按读处理 |
| 7 | 保留 | 读为 0 |

Sticky 错误在复位或新的、已被接受的 `HOLD_SERV` 时清除。若 HOLD 因忙而丢弃，不会清除旧状态。默认同步实现复用 USER1 的 TCK 和 Capture/Shift 采样链。USER2 在每帧扫描窗口开始时只锁存一次状态，TDO 必须在 GW_JTAG 的 TCK 下降沿前稳定。v0.0.8 起，USER2 与 USER1 共用移位阶段控制，首个下降事件后才允许后续上升事件右移。即使 RAM 在首个下降沿前完成应答，本帧也保留原快照。

同步 USER2 为只读链，移位时高位补零，超出配置宽度继续移位也只返回零。33 位调试模式输出 USER1 原始帧的 `[32:8]`和含 Update 翻转位的状态字。异步备选实现仍通过 TCK 域状态同步器回读。

## 4. PC CLI 使用

脚本：`script/tangnano4k_jtag_word_loader.py`。它使用板载 FTDI/BL702 的 D2XX MPSSE 通道，要求 FPGA 已经运行包含该 JTAG loader 的 bitstream。该命令只写活动 SRAM，不下载 `.fs`，也不写板载 Flash。

```powershell
python script/tangnano4k_jtag_word_loader.py path\to\program.bin
```

参数：

```text
--ftd2xx <path>   D2XX DLL 路径；默认值来自 tangnano4k_gpio_jtag_loopback.py
--channel {0,1}   FTDI 通道；默认 0（板载 USB Debugger 的 JTAG 通道）
--config {ver1,ver2}  与当前位流匹配的 USER1 协议，默认 ver2，旧版位流请显式指定 ver1
--user1-scan-width N  与当前位流匹配的 USER1 位数，默认 33
--log <path>      日志文件；默认写入 build/jtag_word_loader_cli_logs/
```

输入必须为 1 至 16384 字节的 raw `.bin`。空文件和超长文件拒绝；短文件只补零到 4-byte 对齐。CLI 会挂起 SERV、写入、逐 word 读回比较、检查 USER2 错误状态，成功后恢复 SERV。失败时若 HOLD 已被接受，CLI 不主动恢复，板上 SERV 保持挂起，避免执行未验证映像。默认日志包含字节数、耗时、读回结果和状态检查。

先查看参数：

```powershell
python script/tangnano4k_jtag_word_loader.py --help
```

## 5. 复用步骤

1. 将 `jtag_user1_word_loader.core` 所在目录加入 FuseSoC library 搜索路径。使用 `fusesoc core-info stonechs:serv:jtag_user1_word_loader:0.1.0` 查看 core 元数据；将该 core 作为依赖加入 SoC 工程，或把 `core.v`、`ram.v`、`ip.v` 三个文件加入已有工程。该通用 RTL core 本身不指定 FPGA flow/tool，因此不能单独以 `fusesoc run` 构建位流。
2. 若已有 JTAG PHY，实例化 `jtag_user1_word_loader_ip`，将 TAP 的 DR qualifiers、USER1/USER2 选择和 TDO 对接，并按端口表连接系统时钟、复位和总线。
3. 若目标为 Gowin 且可用 `GW_JTAG`，可复用 `gw_jtag_user1_word_loader`。默认 `USE_SYSCLK_TCK=1`，USER1/USER2 共用系统时钟采样链。换器件、时钟或布线后应重新验证 TDI/TCK 采样关系和 TDO 时序。
4. 将 `o_serv_hold`、总线仲裁和 RAM 读数据接入目标 SoC；确认请求期间地址和控制稳定，ACK/ERR 方式匹配本控制器。
5. 使用兼容协议的主机软件。现有 Python CLI 的 D2XX/MPSSE 命令按 Tang Nano 4K 板载 BL702 行为编写；其他 FTDI桥接固件或 JTAG 控制器需移植 PHY 命令层，不能只换 DLL 就认为兼容。
6. 先跑仿真及综合，再检查目标板 USER1/USER2 ID/读写回环、USER2 溢出与错误位、SERV hold/resume、最大数据映像耗时。

## 6. 当前验证边界与已知限制

- 通用 RTL 是 PHY-independent 的协议/总线逻辑，不意味着其 TCK 输入已有跨厂商时序认证。厂商 TAP 原语、扫描时序、电气属性和 I/O 约束仍由集成方验证。
- 同步版要求 USER1 和 USER2 分别连续移完各自的配置位宽。帧内进入 Pause-DR 再恢复会导致 USER1 提交残帧。一级采样仍有跨时钟域风险，详见[时序评估](高云GW_JTAG用户接口时序说明与同步设计评估.md)。
- 总线为单 outstanding、CYC-only Wishbone-like；它不是完整 Wishbone B4 master。
- 开环 CLI 每条 token scan 后固定插入 32 个空闲 TCK，不具备 host backpressure。系统侧忙时会丢 token 并由 USER2 sticky 标志报告。
- `MEM_BYTES` 只限制 loader 访问；集成层还必须确认对应 RAM 真正存在且仲裁安全。
- 板级 CLI 与 MPSSE 适配仍面向 Tang Nano 4K。通用 RTL 不自动使 PC 软件兼容其它板卡。
- 本次重构需分别记录通用 RTL 仿真、Tang Nano 4K 工程构建/综合与实板验证；某一项通过不代表其它项通过。

## 7. 验证记录

- v0.0.15 的仿真和构建结果见[项目状态](project_status.md)。本次默认切换未上板。

- Icarus Verilog：`iverilog -g2012 -s jtag_user1_word_loader_ip SRC/Async/jtag_user1_word_loader_core.v SRC/jtag_user1_word_loader_ram.v SRC/Async/jtag_user1_word_loader_ip.v` elaboration 通过。
- 集成仿真：`script/test_tangnano4k_jtag_word_loader_system.ps1 -OutputDir build/jtag_ip_api_system_sim -ServWidth 4` 通过；Verilator 5.055 devel、WinLibs G++ 16.2.0。
- CLI 离线检查：`python script/test_tangnano4k_jtag_word_loader_cli.py`（5/5 通过）和 `python script/tangnano4k_jtag_word_loader.py --help` 通过。
- FuseSoC：`fusesoc core-info stonechs:serv:jtag_user1_word_loader:0.1.0` 能识别 core 元数据。该 core 不指定厂商 flow/tool，故不能单独生成位流。
- Tang Nano 4K：`script/build_tangnano4k_jtag_word_loader.ps1 -SourceWorkDir build\award-winning_serv_servant_1.4.0\tangnano4k -OutputDir build\jtag_ip_api_gowin_build -WithCSR 0 -ServWidth 4` 综合、P&R 和 `.fs` 生成通过，Gowin Education V1.9.11.03，器件 GW1NSR-LV4CQN48PC6/I5。P&R 有 TCK 时钟未约束 TA1132 警告。
- 本阶段未下载新位流到 FPGA，未验证重构后的 CLI 实板行为，也未验证其它厂商 JTAG PHY。
