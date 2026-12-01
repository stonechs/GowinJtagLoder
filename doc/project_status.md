# 项目状态

## 副本来源与范围

- 2026-12-01 从 `D:\2026work\FPGASERV` 复制整理；源项目版本为 v0.0.55；此独立项目初始版本为 v0.0.1。
- 包含通用 USER1 loader RTL、Gowin `GW_JTAG` 适配、Tang Nano 4K/SERV 集成、FuseSoC core 元数据、PC D2XX/MPSSE CLI、testbench、仿真与压力测试脚本、接线示例和 44 字节 blinky 样例。
- `rtl/` 与 `servile/` 是此板级示例和集成仿真需要的 SERV 源码快照；文件许可信息见根目录 `LICENSE`。
- 原仓库 `build/` 中的位流、工具日志和临时产物未复制。文档中的原验证结果是历史记录，不能替代在本目录重新构建/测试。

## 当前可用入口

- 接口和协议：[`JTAG极简加载IP接口与使用说明.md`](JTAG极简加载IP接口与使用说明.md)
- 无厂商集成示例：[`../examples/jtag_user1_word_loader_ip_example.v`](../examples/jtag_user1_word_loader_ip_example.v)
- 板级顶层：[`../servant/servant_tangnano4k_word_loader.v`](../servant/servant_tangnano4k_word_loader.v)
- PC CLI：[`../script/tangnano4k_jtag_word_loader.py`](../script/tangnano4k_jtag_word_loader.py)
- 运行命令：根目录 [`README.md`](../README.md)

## 验证状态

- 源项目记录的 2026-12-01 USER1 末位标记定向 Verilator 仿真通过；最终位流对五种完整 16 KiB 数据模式和最高 RAM 地址 `0x3FFC` 做过板级逐字读回验证。结果详见 [`TangNano4K单核SERV_JTAG_RAM装载进展.md`](TangNano4K单核SERV_JTAG_RAM装载进展.md) 与 [`known_failures.md`](known_failures.md)。
- 源项目记录的 1-bit SERV、压缩指令、27 MHz Dhrystone 三轮实板测量和 16 KiB 下载测试也保留在进展文档中。
- 2026-12-01 在本独立副本内重新验证：PC CLI 离线测试 5/5 通过；USER1 末位标记 Verilator 仿真通过；RAM read/continuation testbench 通过；SERV W=1、COMPRESS=1 系统集成仿真通过；通用例化示例 Icarus elaboration 通过；FuseSoC `--cores-root . run --setup --target=tangnano4k servant` 成功展开 Gowin 工程输入。
- 本次未在副本目录运行 Gowin 综合/P&R，也未重新下载位流或做板测；需按目标板和本机工具路径继续验证。
- 新增 [`Agent交接说明.md`](Agent交接说明.md)，供后续 Agent 接手时快速了解目录、约束和验证基线。
- P&R 曾有 TCK 时钟未约束 TA1132 警告；实板功能验证不能视作完整 STA 签核。

## 遗留事项

- 本副本的板级下载依赖 Gowin IDE/Programmer 与 D2XX DLL；默认 Windows 路径需要按本机安装情况调整。
- `jtag_user1_word_loader.core` 是通用 RTL IP，不包含 TAP、I/O、电平转换、RAM 或仲裁器。
- 现有 PC CLI 面向 Tang Nano 4K 板载 BL702 的 MPSSE 兼容行为；不能直接假定适用于任意 FTDI/JTAG 控制器。
