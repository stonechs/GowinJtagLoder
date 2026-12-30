# GoWinJtagLoader

Tang Nano 4K USER1 JTAG RAM loader 与可复用 RTL IP 的独立整理副本。通用 USER1/USER2 扫描协议、Wishbone-like RAM master、Gowin `GW_JTAG` 适配、SERV 板级集成、PC 端 D2XX/MPSSE CLI、仿真测试和记录文档均已放入本目录。

## 快速入口

- [`doc/JTAG极简加载IP接口与使用说明.md`](doc/JTAG极简加载IP接口与使用说明.md)：接口、协议、USER2 状态和 CLI 操作说明。
- [高云 GW_JTAG 用户接口时序说明与同步设计评估](doc/高云GW_JTAG用户接口时序说明与同步设计评估.md) 对照标准 TAP 和板上实测。v0.0.8 的 USER1 和 USER2 均在首次下降事件后才允许移位，仍需连续扫描，不支持帧内 Pause-DR 续传。
- [`examples/jtag_user1_word_loader_ip_example.v`](examples/jtag_user1_word_loader_ip_example.v)：无 Gowin 原语依赖的最小 IP 接线示例。
- [`SRC/servant_tangnano4k_word_loader.v`](SRC/servant_tangnano4k_word_loader.v)：Tang Nano 4K + SERV + 16 KiB RAM 的板级顶层。
- [`script/tangnano4k_jtag_word_loader.py`](script/tangnano4k_jtag_word_loader.py)：主机端 `.bin` 加载、逐字读回和状态检查 CLI。
- [`examples/samples/blinky.bin`](examples/samples/blinky.bin)：44 字节示例程序；来源工程记录过通过 JTAG loader 下载和回读。
- [`doc/project_status.md`](doc/project_status.md)：本副本的范围、验证记录和依赖状态。
- [`doc/Agent交接说明.md`](doc/Agent交接说明.md)：可交给新 Agent 的项目背景、执行约定和验证边界。

## 主机端使用

先确认 FPGA 已经运行包含 USER1 loader 的位流，再执行：

```powershell
python .\script\tangnano4k_jtag_word_loader.py ./examples/samples/blinky.bin
```

从 v0.0.15 起，下载、冒烟和压力测试默认使用 **ver2、33 位**。若 FPGA 运行旧的 ver1 位流，请追加 `--config ver1`。若 ver2 扫描长度改为 40 位，请追加 `--user1-scan-width 40`。直接执行 Python 时，主机无法自动判断板上的协议和长度。

查看选项：

```powershell
python .\script\tangnano4k_jtag_word_loader.py --help
```

CLI 使用 Tang Nano 4K 板载 BL702 的 D2XX/MPSSE 兼容接口。输入为 1–16 KiB raw `.bin`；短文件只补齐到 4 字节边界。默认流程会挂起 SERV、下载并逐 word 回读比对、检查 USER2 错误位，成功后恢复 SERV。失败时若 HOLD 已生效，SERV 会保持挂起。

## 仿真和离线检查

需要 Verilator、C++ 编译器及 Python 3：

```powershell
python .\script\test_tangnano4k_jtag_word_loader_cli.py
.\script\test_tangnano4k_build_config.ps1
.\script\test_jtag_user1_word_loader_sync.ps1 -OutputDir build\sync_test
.\script\test_jtag_user1_word_loader_sync.ps1 -User1Protocol 1 -OutputDir build\sync_ver1
.\script\test_tangnano4k_jtag_word_loader_system.ps1 -OutputDir build\system_test -ServWidth 1 -ServCompress 1
```

测试输出写到忽略目录 `build/`。末位标记方案的重点 RTL 测试为同步 USER1 扫描、HOLD 和 RAM continuation 读回；系统仿真再覆盖 SERV 集成路径。

## Tang Nano 4K 构建

板级构建依赖 Gowin Education、FuseSoC/Edalize 和本目录所带的 SERV/servile 源快照。先将本目录注册为 FuseSoC library（每台机器只需一次）：

```powershell
fusesoc library add GoWinJtagLoader .
```

如果 `fusesoc` 命令未加入 PATH，可使用本机 Python Scripts 目录中的 `fusesoc.exe` 完成注册。也可用 `fusesoc --cores-root . --cores-root 3party run --setup --target=tangnano4k servant` 单独检查 FuseSoC 工程展开；此命令只生成构建输入，不运行 Gowin P&R。

### 选择构建配置

从 v0.0.15 起，省略 `-Config` 等效于 `-Config ver2`，使用优化后的同步方案。[ver1](script/config/ver1.psd1) 保留旧协议。默认字地址为 16 位，`-JtagWordAddrWidth 22` 仅覆盖当次构建，样例 RAM 仍为 16 KiB。配置名与 `VERSION` 中的项目版本独立。

```powershell
# 只看生效参数，不运行综合
.\script\build_tangnano4k_jtag_word_loader.ps1 -ShowConfig

# 生成 SRAM 位流、Gowin 工程和资源报告
.\script\build_tangnano4k_jtag_word_loader.ps1
.\script\build_tangnano4k_jtag_word_loader.ps1 -JtagWordAddrWidth 22
.\script\build_tangnano4k_jtag_word_loader.ps1 -Config ver1
.\script\build_tangnano4k_jtag_word_loader.ps1 -Config ver2 -JtagUser1ScanWidth 40
```

同步配置 [ver2](script/config/ver2.psd1) 将 USER1 控制位移到最低位。控制帧中 `[1]=1` 单独选择 SET_ADDR，其他命令编号在 `[8:2]`。写入和读回数据均在 `[32:1]`。扫描长度默认和最小均为 33 位，长帧高位补零。详见[帧格式与扫描长度说明](doc/USER1_ver2帧格式与扫描长度功能点详细修改说明书.md)。

v0.0.13 的 ver2 将字地址低 5 位复用为扫描计数器，高位从 TDI 串行装载，低位在 Update-DR 一次写回。普通递增只需一个系统时钟，低位溢出时高位串行加一。默认 16 位字地址在溢出时额外用 11 拍，期间 USER2 报告 BUSY。主机帧格式不变。详见[低五位复用与高位串行进位说明](doc/ver2低五位计数复用与高位串行进位功能点详细修改说明书.md)。

v0.0.14 起，ver2 复用移位状态的最高位和旋转期间的地址有效位。详见[扫描与地址控制优化](doc/ver2扫描及地址控制优化功能点详细修改说明书.md)。异步方案仍用 `-Config ver1 -JtagTckSync 0`。

| ver2 参数组 | 默认值 |
|---|---|
| SERV | `ServWidth=4`、`WithCSR=0`、`ServCompress=0` |
| USER1 | `JtagUser1Protocol=2`、`JtagUser1ScanWidth=33` |
| JTAG | `JtagTckSync=1`、`JtagDebugTrace=0`、`JtagUser2ScanWidth=8`、`JtagWordAddrWidth=16` |
| 异步备选 | `JtagTckDelayStages=8`，同步模式下不插入延迟链 |
| 时钟和位流 | `SysClockMHz=27`、`JtagTckMHz=1.0`、`SecurityBit=0` |

**新增配置**时，复制最接近的配置文件，例如复制 `script/config/ver2.psd1` 为同目录下的 `ver3.psd1`，修改后用 `-Config ver3 -ShowConfig` 检查。旧配置缺省的 `JtagUser1Protocol`、`JtagUser1ScanWidth` 分别取 1 和 33。协议 1 固定 33 位，协议 2 要求 `JtagTckSync=1`。配置名以英文字母开头，可包含数字、下划线和连字符。原有命令行选项继续生效，例如 `-Config ver1 -JtagTckMHz 0.8` 仅覆盖本次构建的 TCK 约束。显式指定与配置文件相同的值仍使用原配置的交付目录。

每次构建默认在 `build/<配置名>/<时间戳>/tangnano4k/` 生成工程，也可通过 `-OutputDir` 指定新的目录。工程和交付目录均包含 `build_config.json`，记录项目版本、配置名、是否有覆盖和实际参数。

| 构建方式 | 交付目录 |
|---|---|
| 默认 ver2 | `release/v<项目版本>/` |
| 其他命名配置 | `release/v<项目版本>/configs/<配置名>/` |
| 命令行改变配置值 | `release/v<项目版本>/configs/<配置名>/custom-<时间戳>/` |

所有 Tang Nano 4K 构建入口默认使用 27 MHz 系统时钟；构建脚本也可用 `-SysClockMHz 54` 显式选择 54 MHz。脚本使用本机 Gowin 安装路径（可通过 `-GowinRoot` 指定），并默认按 1 MHz 约束 `tck_pad_i`（可通过 `-JtagTckMHz` 指定目标 TCK）。`-SecurityBit 0` 关闭 Gowin 配置 SRAM 的 Security Bit，使 Programmer 可执行 SRAM 回读校验；设置为 1 时位流不可读回/校验。当前跨时钟 setup/hold 路径仍需结合 CDC 结构评估；构建通过不等于时序签核、位流已下载或通过实板验证。

板级验收脚本 `script/test_tangnano4k_jtag_word_loader_board.ps1` 会对 FPGA 配置 SRAM 编程，并通过 JTAG 写入/回读片内 RAM；它不写 Flash。执行前确认连接的是目标板，日志保存在 `build/`。

省略 `-Bitstream` 时，板测脚本选择当前版本交付根目录下的 `project.fs`。脚本从交付目录或构建根目录的 `build_config.json` 读取协议和位数。显式参数与清单冲突会在编程前报错。旧清单缺少协议字段时按 ver1 处理。无清单、无参数时按 ver2、33 位处理。单独复制旧 ver1 位流时请带上清单或显式指定 `-Config ver1`。

```powershell
$version = (Get-Content .\VERSION -Raw).Trim()
.\script\test_tangnano4k_jtag_word_loader_board.ps1 -Bitstream "release\v$version\project.fs"
```

该板测流程在 SRAM Program and Verify 通过后，会先运行 JTAG loader 环回冒烟测试，再下载并逐字读回指定 `.bin`。单独测试已运行的 loader 时，可执行：

```powershell
python .\script\test_tangnano4k_jtag_word_loader_smoke.py --channel 0
```

冒烟测试覆盖 RAM 起始地址和末尾地址 `0x3FFC` 的 8 个数据模式，保存并恢复被测的 8 个 SERV RAM word；测试阶段包含 D2XX 初始化和 HOLD/恢复，要求总耗时不超过 5 秒。失败时若 RAM 恢复未确认，SERV 会保持挂起。

## 文件布局

- `SRC/`：同步主推实现、Gowin PHY 适配和 Tang Nano 4K 集成；`SRC/Async/`：异步 TCK 域备选实现。`3party/`：SERV 上游源码、FuseSoC core 清单及历史背景文档。
- `3party/rtl/`、`3party/servile/`：SERV 仿真及板级构建所需的 CPU 源码快照。
- `bench/`、`script/`：testbench、仿真/离线/板测脚本和主机工具。
- `script/constraints/`：Tang Nano 4K 的 CST 引脚约束和 SDC 时钟约束。
- `examples/`：通用 IP 接线示例；`examples/samples/`：可加载的 `.bin` 演示程序。
- `doc/`：接口、需求、阶段计划、资源和历史验证记录。

这是从 FPGASERV v0.0.55 复制整理出的项目，不是独立重新验证或重新发布的硬件版本。复制保留了源文件和验证记录；后续修改请以本项目中的实际构建和测试结果更新状态页。
