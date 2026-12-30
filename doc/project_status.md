# 项目状态

## 副本来源与范围

- 2026-12-01 从 `D:\2026work\FPGASERV` 复制整理；源项目版本为 v0.0.55；此独立项目初始版本为 v0.0.1。
- 包含通用 USER1 loader RTL、Gowin `GW_JTAG` 适配、Tang Nano 4K/SERV 集成、FuseSoC core 元数据、PC D2XX/MPSSE CLI、testbench、仿真与压力测试脚本、接线示例和 44 字节 blinky 样例。
- `3party/rtl/` 与 `3party/servile/` 是此板级示例和集成仿真需要的 SERV 源码快照；文件许可信息见根目录 `LICENSE`。
- 原仓库 `build/` 中的位流、工具日志和临时产物未复制。文档中的原验证结果是历史记录，不能替代在本目录重新构建/测试。

## 当前可用入口

- 接口和协议：[`JTAG极简加载IP接口与使用说明.md`](JTAG极简加载IP接口与使用说明.md)
- 无厂商集成示例：[`../examples/jtag_user1_word_loader_ip_example.v`](../examples/jtag_user1_word_loader_ip_example.v)
- 板级顶层：[`../SRC/servant_tangnano4k_word_loader.v`](../SRC/servant_tangnano4k_word_loader.v)
- PC CLI：[`../script/tangnano4k_jtag_word_loader.py`](../script/tangnano4k_jtag_word_loader.py)
- 运行命令：根目录 [`README.md`](../README.md)

## 验证状态

- 源项目记录的 2026-12-01 USER1 末位标记定向 Verilator 仿真通过；最终位流对五种完整 16 KiB 数据模式和最高 RAM 地址 `0x3FFC` 做过板级逐字读回验证。结果详见 [`TangNano4K单核SERV_JTAG_RAM装载进展.md`](../3party/doc/TangNano4K单核SERV_JTAG_RAM装载进展.md) 与 [`known_failures.md`](known_failures.md)。
- 源项目记录的 1-bit SERV、压缩指令、27 MHz Dhrystone 三轮实板测量和 16 KiB 下载测试也保留在进展文档中。
- 2026-12-01 在本独立副本内重新验证：PC CLI 离线测试 5/5 通过；USER1 末位标记 Verilator 仿真通过；RAM read/continuation testbench 通过；SERV W=1、COMPRESS=1 系统集成仿真通过；通用例化示例 Icarus elaboration 通过；FuseSoC `--cores-root . run --setup --target=tangnano4k servant` 成功展开 Gowin 工程输入。
- 2026-12-01 在本副本目录重新完成样例 Gowin 构建：SERV W=1、COMPRESS=1、CSR=0、27 MHz、JTAG 同步采样开启。`JTAG_TCK_DELAY_STAGES=8` 只是参数值；同步采样分支不实例化 LUT 延迟链。综合层级报告中 `jtag_loader` 累计 201 LUT、203 FF；其中 `system_clock_sampler.loader_ip` 含 RAM controller 累计 201 LUT、203 FF。整机 P&R 报告为 804 LUT、43 ALU、461 FF、9/10 BSRAM。原默认安全位开启，Operation 4 因而无法校验；现已在构建脚本加入 `-SecurityBit` 参数并默认关闭。关闭安全位重建的位流位于 `build/handoff_sample_w1_rvc_27mhz_security_off/tangnano4k/`，SHA-256 `0295B4E7A17DA49F7C1325EED7B970DDD078FD4AC765E0A0F0723BB3B2634396`。Programmer SRAM Program and Verify 通过；新建板级 JTAG 冒烟脚本覆盖地址 `0x0000` 与 `0x3FF0..0x3FFC` 的 8 个环回模式，先保存并恢复原 RAM 内容，USER2 状态及 SERV 恢复均通过，耗时 1.010 秒。随后 `examples/samples/blinky.bin` 下载 11 个 word 并逐 word 读回匹配，用时 0.606 秒。P&R 仍报 TCK 未约束 TA1132，未作时序签核；只写配置 SRAM 和 SERV RAM，未写 Flash。日志和安全位失败记录见 [`known_failures.md`](known_failures.md)。
- 新增 [`Agent交接说明.md`](Agent交接说明.md)，供后续 Agent 接手时快速了解目录、约束和验证基线。
- 2026-12-01 按 [`Gowin Jtag loader resource optimization.md`](Gowin%20Jtag%20loader%20resource%20optimization.md) 实施 USER2 扫描宽度（默认 8）、RAM 内部 word address（默认 16 位）及 USER1 单缓冲/忙时丢新帧溢出处理。定向仿真覆盖 USER2 宽度 8/33、word address 宽度 12/16、延迟 ACK 下 RESUME 丢帧；系统集成仿真通过。Gowin 27 MHz W=1/RVC 构建后 loader 为 124 LUT、131 FF（基线 201/203），整机 P&R 为 736 LUT、389 FF。初始优化构建有 TA1132 TCK 未约束警告；之后已由构建脚本加入可配置 TCK 约束并完成独立重建，详情见下条。优化前 Git tag：`pre-resource-optimization-20261201`。
- 2026-12-01 TCK 约束功能：构建脚本新增 `-JtagTckMHz`（默认 1 MHz，源自 CLI 请求的名义 TCK，物理引脚频率未测量），新位流位于 `build/optimization_final_w1_27mhz_tck1_retry/tangnano4k/`，SHA-256 `C814EE473992704D6E73C876693F205BCC7535EA9647EFD04A5FAF4F91DD684D`。P&R 日志不再有 TA1132；STA 报告 3 个 setup、30 个 hold 违规端点，代表性违规落在 `sys_clk` 到 `jtag_tck` 的状态同步器首级，最差 setup -5.765 ns、hold -2.112 ns。综合还报告 `$display` 仿真语句被忽略（EX3858）及未使用 `servile_mux` 实例被优化移除（NL0002）；两项不影响当前实现功能，是否消音可单独决定。新位流尚未上板验证，不能视作时序签核。功能点说明见 [`TCK时钟约束功能点详细修改说明书.md`](TCK时钟约束功能点详细修改说明书.md)。
- 2026-12-01 统一默认系统时钟为 27 MHz：Gowin 构建脚本、直接 FuseSoC Tang Nano 4K 顶层和基础 SDC 均改为 27 MHz；脚本显式 `-SysClockMHz 54` 覆盖仍可用。省略 `-SysClockMHz` 的 W=1/RVC/JTAG同步构建已完成 P&R，报告 `sys_clk=27.000 MHz`、Actual Fmax 49.132 MHz，位流 SHA-256 `AC0851475860798811F8B1E1E15EECF095813D0A3D4AA7A45E0EF84F7D9B9D0C`。另行显式 54 MHz 构建成功，报告 `sys_clk=54.000 MHz`。两份新位流都尚未上板验证。说明见 [`默认构建系统时钟27MHz功能点详细修改说明书.md`](默认构建系统时钟27MHz功能点详细修改说明书.md)。
- 2026-12-01 优化版完成 Tang Nano 4K 实板验证：GW1NSR-4C SRAM Program and Verify 通过；USER1 冒烟测试在 `0x0000`、`0x3FF0..0x3FFC` 读写 8 words，保存并恢复原数据，耗时 1.121 秒；随后将自动生成的 16 KiB/4096-word 图样写入 SERV RAM 并逐字读回一致，耗时 1.739 秒，SERV RESUME 状态确认成功。位流 SHA-256：`3F51FDB587CFE2ACFC4FFF78546B1B16C96DC60447DE3A31351E5F4881FCE7DF`。日志：`build/jtag_word_loader_cli_logs/board-{program,smoke,load}-20261201-101700.log`。该验证是功能板测，不构成 TCK 时序签核；未写 Flash。
- 初始 P&R 曾有 TCK 时钟未约束 TA1132；当前独立重建已约束名义 1 MHz TCK，但仍有跨时钟 setup/hold 违规待按 CDC 结构处理。实板功能验证不能视作完整 STA 签核。

## 遗留事项

- 本副本的板级下载依赖 Gowin IDE/Programmer 与 D2XX DLL；默认 Windows 路径需要按本机安装情况调整。
- `jtag_user1_word_loader.core` 是通用 RTL IP，不包含 TAP、I/O、电平转换、RAM 或仲裁器。
- 现有 PC CLI 面向 Tang Nano 4K 板载 BL702 的 MPSSE 兼容行为；不能直接假定适用于任意 FTDI/JTAG 控制器。

- 2026-12-01 USER1 RAM 读回缓存优化：系统同步 IP 将 RAM controller `BUFFER_READ_DATA` 设为 0，在下一次 USER1 Capture/Shift 时直接把 SERV RAM 当前地址的输出采入既有 33 位扫描寄存器；读 ACK 后暂不递增地址，Capture 采样时才递增，RAM 输出不增加保持逻辑；通用 TCK 域 IP 保持默认 32 位缓存。27 MHz P&R 层级资源：RAM controller 53→21 FF、46→45 LUT；jtag_loader 131→99 FF、124→123 LUT；整机 389→357 FF、739→732 LUT。位流 SHA-256 `71DF4C7BB5B6692CA143628972CEAAC00155FC72440E7AE25458A105933549DA`，无 TA1132 未约束 TCK 警告。RAM 两种地址宽度和通用 USER1 读回仿真通过；系统同步仿真仍失败于扫描 token 右移一位（期望 `0x104000000`、实际 `0x102000000`），Update-DR 标记滞留已作单独收尾修正。该同步读回方案尚未板测，暂不验证该位流到板上。功能点说明见 [`USER1读回缓存移入扫描寄存器功能点详细修改说明书.md`](USER1读回缓存移入扫描寄存器功能点详细修改说明书.md) 和 [`USER1 Update-DR最终采样同步收尾功能点详细修改说明书.md`](USER1%20Update-DR最终采样同步收尾功能点详细修改说明书.md)。

## 2026-12-01 补充：USER1 token 对齐与 RAM Capture 后递增已定位并修复

- USER2 宽度 8/33 的同步测试曾报告期望 token `0x104000000`、实际收到 `0x102000000`。逐拍追踪发现 `scan_phase` 尚为 `SCAN_SHIFT` 时，Update-DR 上升沿满足旧移位条件；事件状态为 `capture_shift_sync_sys=0`、`update_sync_sys=1`，因此 payload 被额外右移一位。修复为仅在 Capture/Shift 有效且 Update 未到达时推进移位寄存器。Capture/Shift 有效期间的首个上升沿是正常 TDO 推进，未跳过。
- 独立的 `last_sample_pending` Update-DR 收尾处理仍保留。修复后 USER2 宽度 8/33 的 token 对齐测试均通过，`0x104000000` 原样接收。
- 移除 32 位读缓存后，RAM 地址不能在 ACK 时立即递增：SERV RAM 输出在 CYC 空闲时仍自由跟随地址。按用户要求不新增 RAM 输出保持；读 ACK 设置 pending，下一次被接受的 Capture 先采当前地址输出、同拍启动递增。连续读回和地址断言通过。
- 最终 27 MHz P&R 位流：`build/capture_increment_final27/tangnano4k/impl/pnr/project.fs`，SHA-256 `C9DF0D3B3ABCEC66B1261066F330A0B3597A7BE01F7C9349CC2AC736F012B20F`；整机 358 FF、741 LUT、9 BSRAM。最终位流尚未上板，因此记录只确认仿真和 P&R。
- 对照优化前标签 `pre-resource-optimization-20261201` 的原始同步测试（2026-12-01）：旧版在当前收尾刺激下因 `last_sample_pending=1`、mailbox 未提交而失败，不是成功收到错误 token；pending 收尾修复后错误才变为可见的 `0x104000000→0x102000000`。这不是 RAM 缓存优化导致的移位变化。此前实板是否命中同样时序尚无 A/B 证据。
- 2026-12-01 最后一位时序复核：主机第 33 位在 TMS=1 的最后移位上升沿发送，Update 随后才发生。原 Capture/Shift qualifier 门控在该沿后立即撤销 qualifier 的仿真中漏移一位（`0x104000000→0x108000000`）；已改为仅以同步 Update 排除随后非移位上升沿。USER2 8/33 位的 qualifier 默认及提前撤销仿真均通过，负时序 `deassert_mode=2` 未通过。最终 27 MHz P&R 为 358 FF/711 LUT/9 BSRAM，位流 SHA-256 `29EBB7EAE7C48A27BCF2E6E71D0D381357FEED105073956B0604894FD6774D43`，尚未上板。
- 2026-12-01 最终位流实板结果：SHA-256 `29EBB7EAE7C48A27BCF2E6E71D0D381357FEED105073956B0604894FD6774D43`，SRAM Program/Verify 通过；`0x0000` 与 `0x3FFC` 等 8 word 冒烟保存恢复通过（1.065 秒）；16 KiB/4096 word 逐字读回通过（1.557 秒），SERV RESUME 成功。日志 `build/jtag_word_loader_cli_logs/board-{program,smoke,load}-20261201-125406.log`。未写 Flash。`deassert_mode=2` 仿真中 token 正确但 HOLD 未执行；真实 GW_JTAG 对应 qualifier 延时尚无波形证据。
- 2026-12-01 USER1 最后一位根因修正：用户指出 Update 不能作为移位门控后，定位到 `SCAN_SHIFT` 在最后 qualifier 已撤销的 TCK 下降事件读取旧 pending=0，漏掉末位完成；已直接在该下降事件检查 qualifier 并进入 `SCAN_COMPLETE`，撤销所有新增移位门控。USER2 8/33 的 qualifier 默认/提前撤销仿真均 PASS；延迟撤销 mode2 未通过，真实 GW_JTAG 对应时序待确认。最终 27 MHz P&R 358 FF/727 LUT/9 BSRAM，位流 SHA-256 `C998741B76DA8F6C9B51C674FB84C46973FE8B2BB06657C0673F81EEE373232B`；SRAM Verify、8 word 冒烟、16 KiB 逐字读回实板均 PASS，日志 `build/jtag_word_loader_cli_logs/board-{program,smoke,load}-20261201-130238.log`。未写 Flash。
- 2026-12-01 USER1 末位 pending 精简：`SCAN_SHIFT` 在 qualifier 撤销后的首个 TCK 下降事件直接接收最终位，故删除冗余 `last_sample_pending` FF、置位逻辑及 bench 内部引用；TCK 上升移位不依赖 Update 或 qualifier 门控。USER2 8/33 × qualifier 默认/提前撤销四组仿真均 PASS；延迟撤销 mode2 未通过，真实 GW_JTAG 时序待确认。默认 27 MHz P&R loader 99 FF/129 LUT、整机 357 FF/749 LUT/9 BSRAM；位流 SHA-256 `DB79E0D1BA0B227DE5C0900C25E0C9F043D77F4EEDC6F3726BB1EA37A660912A`。实板 SRAM Verify、8 word 冒烟、16 KiB 逐字读回均 PASS，日志 `build/jtag_word_loader_cli_logs/board-{program,smoke,load}-20261201-135215.log`，未写 Flash。
- 2026-12-01 Update/SCAN_SHIFT 逐拍断言：bench 在每个系统时钟上升沿检查同步 Update 与本地 SCAN_SHIFT 重叠。USER2 8/33 × qualifier 默认/最后有效上升沿后立即撤销四组完整仿真均 PASS、无重叠；仅延迟到 Exit1→Update 后撤销的 mode2 在 t=14.643 μs 触发断言，`tck_rise=1`、`capture_shift_sync=0`、`update_sync=1`、`scan_phase=SHIFT`。这是 bench 注入的迟撤销时序；真实 GW_JTAG 是否产生同样组合仍需测量。断言只改 bench，DUT 位流不变。
- 2026-12-01 用户更正 mode 2 定义：qualifier 延迟到 Exit1-DR→Update-DR 上升沿之后撤销在真实 GW_JTAG 时序中不可能发生；mode 2 仅是人工故障注入，不是待支持或待测量的硬件边界。此前为该用例尝试的 `!update_sync_sys`/qualifier 移位门控已全部撤销。有效时序的 mode 0/1 四组仿真与最终位流板测结果保持通过。
- 2026-12-01 最新实板复测：当前 `build/no_pending_final27/tangnano4k/impl/pnr/project.fs` 的 SHA-256 为 `DB79E0D1BA0B227DE5C0900C25E0C9F043D77F4EEDC6F3726BB1EA37A660912A`；Tang Nano 4K SRAM Program/Verify 成功。USER1 冒烟覆盖 RAM `0x0000` 和最终字 `0x3FFC` 等 8 word，保存/恢复原 RAM 内容、HOLD/READBACK/RESUME 均通过（1.107 秒）；随后 16 KiB/4096 word 逐字读回匹配并 RESUME（1.500 秒）。日志 `build/jtag_word_loader_cli_logs/board-{program,smoke,load}-20261201-140412.log`。仅写配置 SRAM 和 SERV RAM，未写 Flash。- 2026-12-02 目录迁移：JTAG loader 与 Tang Nano 4K 集成 RTL 移至 `SRC/`；SERV 上游 `rtl/`、`servile/`、SERV 专用 `servant/` 和历史 SERV/JTAG 设计文档移至 `3party/`。更新 FuseSoC、构建/测试脚本和 README 路径。同步 loader 仿真 PASS；27 MHz Gowin 综合/P&R PASS；生成工程 38 个源文件引用均存在。实板未复测。- 2026-12-02 目录迁移后实板验证：位流 `build/post_migration_gowin/tangnano4k/impl/pnr/project.fs`（SHA-256 `3D4B5EB7ABE5A1397670DC645A6C23FBA0BC8501A5A09FA4E4D18022802D5DD6`）SRAM Program/Verify 成功；USER1 8 word 冒烟（含 0x0000 与 0x3FFC）、RAM 原值恢复通过（1.005 秒）；16 KiB/4096 word 写入与逐字节回读一致，SERV RESUME 成功（1.518 秒）。日志 `build/jtag_word_loader_cli_logs/board-{program,smoke,load}-20261202-211916.log`。仅写配置 SRAM 和 SERV RAM，未写 Flash。
- 2026-12-02 发布目录统一：将 `dist/v0.0.1` 和 `dist/v0.0.2` 中的源代码归档 ZIP、SHA-256 和发布说明并入 `release/vX.Y.Z/`；后续版本归档和构建交付物统一放在 `release/` 下。
- 2026-12-02 示例目录整理：将 `samples/` 合并至 `examples/samples/`，保留独立 README 和 `blinky.bin`；更新根 README 与样例使用命令。
- 2026-12-02 支撑目录整理：CST/SDC 移至 `script/constraints/`；SERV 上游 FuseSoC 清单移至 `3party/`，上游软件镜像移至 `3party/sw/`。构建脚本通过 `--cores-root 3party` 自动 setup，并适配新的 `SRC/` 与约束导出路径。空 SourceWorkDir 自动 setup 后完整 Gowin 综合/P&R PASS；工程 38 个文件引用均有效。
- 2026-12-02 异步实现归档：`jtag_user1_word_loader_core.v` 与 `jtag_user1_word_loader_ip.v` 移至 `SRC/Async/`；RAM controller 保持共用并留在 `SRC/`。更新 root/3party FuseSoC 清单、构建脚本、测试脚本和文档。自动 FuseSoC setup + Gowin 综合/P&R PASS，构建工程 38 个文件引用齐全。异步 Verilator 测试开始编译但未完成：PowerShell 将 g++ stderr 的 `STDOUT_FILENO redefined` 警告作为 NativeCommandError 中断；无 PASS 结果。
- 2026-12-02 版本 v0.0.3 本地归档准备：异步 TCK 域 core/IP 位于 `SRC/Async/`；同步 loader 仍在 `SRC/`。README 本地链接检查 7/7 通过；异步 Verilator USER1 测试 PASS；迁移后的 FuseSoC 自动 setup + Gowin 综合/P&R PASS；目录迁移后实板测试 PASS（见上方记录）。`release/` 为本机忽略目录，版本源码归档与发布记录保存在此目录，不纳入 Git。
- 2026-12-03 v0.0.3 位流复测：`build/async_subdir_verify/tangnano4k/impl/pnr/project.fs`（SHA-256 `E2FA52A13F5583DFF86D35B099B286C8D1F21368A1908AFB8166AF4D84A023FE`）SRAM Program/Verify 成功；USER1 8 word 冒烟及 RAM 原值恢复通过（1.032 秒）；16 KiB/4096 word 逐字节读回一致、SERV RESUME 成功（1.535 秒）。日志 `build/jtag_word_loader_cli_logs/board-{program,smoke,load}-20261203-111253.log`。只写配置 SRAM 和 SERV RAM，未写 Flash。
- 2026-12-03 GitHub 远端发布：将 `stonechs/GowinJtagLoder` 设置为公开仓库；本地 `master`（提交 `2543806`）推送为远端默认分支 `main`，并推送 `pre-resource-optimization-20261201`、`v0.0.1` 至 `v0.0.4` 全部标签。远端引用核验成功；本机 Codex 检查点引用和未跟踪文件未推送。

- 2026-12-14 v0.0.5 将默认 USER2 扫描迁至系统时钟域。同步桥 73 LUT/65 FF，整机 P&R 561 LUT/62 ALU/356 FF/9 BSRAM。8/33 位定向仿真、12 个边界用例、CLI 5/5 和 Gowin P&R 通过。尚未上板验证。详见 [功能说明](USER2系统时钟采样功能点详细修改说明书.md)。

## 2026-12-25 v0.0.6 同步桥精简

基于 v0.0.5（`d08582b`）分离 USER1 移位与末位采样，直接在同步 Update 下降事件提交，精简 BUSY 和只读 USER2，修复等待 ACK 时 Capture 覆盖旧请求的问题。保留全部输入两级同步和 33 位调试。详见 [修改与验证说明](JTAG同步桥精简功能点详细修改说明书.md)。

同配置下同步桥 69 LUT、62 FF，含 RAM 控制器 122 LUT、84 FF。整机 P&R 557 LUT、62 ALU、353 FF、9 BSRAM。系统时钟 Fmax 47.640 MHz，满足 27 MHz 目标。8/33 位定向 Verilator、148 个合法边界组合、CLI 5/5 和 Gowin 构建均通过。交付件在本地 `release/v0.0.6/`。下一步可在获得板级授权后验证 SRAM、TDO 和完整 16 KiB 回读。尚未上板或推送。

### v0.0.6 单板验证

2026-12-25 使用 `release/v0.0.6/project.fs`（SHA-256 `6AFA43EF7E86EA5A82BC49299DBA36EAA20B38914CCB7684A7B81073206E6E64`）在 Tang Nano 4K 上执行 SRAM Program and Verify，校验成功。USER1/USER2 冒烟覆盖 8 words（含 `0x0000`、`0x3FFC`），原值恢复成功，耗时 1.847 秒。随后 16 KiB/4096 words 写入及逐字节读回一致，加载流程耗时 1.589 秒。HOLD/WRITE/READBACK/RESUME 状态为 `0x10/0x30/0x10/0x00`。

日志在 `build/jtag_word_loader_cli_logs/board-{program,smoke,load}-20261225-050702.log`。只写配置 SRAM 和 SERV RAM，未写 Flash。完整 16 KiB 测试覆盖了 SERV RAM，测试图样留在 RAM 中且 SERV 已恢复运行。物理 TCK 频率和 TDO 裕量未用仪器测量。板测通过，未推送。

## v0.0.7 输入一级采样

六路输入改为一级采样，保留 TCK 边沿历史寄存器。同步桥 69 LUT、56 FF，比 v0.0.6 减少 6 FF。整机 P&R 557 LUT、62 ALU、347 FF、9 BSRAM，系统时钟 Fmax 48.247 MHz。定向仿真、148 个边界组合、CLI 5/5 和 Gowin 构建通过。一级采样增加亚稳态风险，尚未上板。详见 [详细说明](JTAG输入一级采样功能点详细修改说明书.md)。

### v0.0.7 单板验证

2026-12-25 使用 `release/v0.0.7/project.fs`（SHA-256 `899CDA2EE6A85F7930DCB6794F0346B9909891DBEA22F6B717CA9596EA3EED02`）完成 Tang Nano 4K SRAM Program and Verify。USER1/USER2 8 words 冒烟及原值恢复通过，耗时 0.997 秒。16 KiB/4096 words 写入和逐字节读回一致，加载流程耗时 1.454 秒，SERV RESUME 状态为 `0x00`。

日志为 `build/jtag_word_loader_cli_logs/board-{program,smoke,load}-20261225-052312.log`。未写 Flash。完整测试覆盖 SERV RAM，测试图样留在 RAM 中。标称 TCK 1 MHz，物理频率及亚稳态未测量。此次功能测试不能证明一级采样的长期可靠性。

### v0.0.7 压力测试

同一位流、标称 1 MHz TCK，运行 10 轮全 RAM 压力测试。全零、全一、交替位、地址图样、固定种子随机图样各 10 次，50/50 写入和读回匹配，共校验 800 KiB（204800 words）。末字边界检查 10/10 通过。每次全量写读平均 1.071 秒，范围 1.027～1.448 秒。USER2 状态检查均通过。

日志位于 `build/jtag_word_loader_stress/v007_10rounds/`。脚本结束后 SERV 保持 HOLD，RAM 留有测试数据。未写 Flash。此测试未测量物理 TCK 或亚稳态。

### 2026-12-26 · v0.0.7 高云用户接口时序评估

基线 `f781bb2`，独立采样实验 `exp/user1_scope_20261225`（`6da614b`）。[时序说明与同步设计评估](高云GW_JTAG用户接口时序说明与同步设计评估.md) 汇总了 100 帧 USER1 实测。连续 33 位回放 192/192 正确，暂停 7 位后续移 26 位的 16 次回放均提交残帧。当前 CLI 保持连续扫描。USER2 在人为构造的 CS 提前跨拍条件下可漏掉首位，尚无板上故障证据。后续优先验证 USER2 对齐和输入同步可靠性，接入其他主机前需处理 Pause-DR。此次只更新文档，未更改 RTL 或重新配置单板。

### 2026-12-27 · v0.0.8 USER2 首次下降沿启动移位

USER2 与 USER1 共用 `SCAN_SHIFT`，首个下降事件后才允许右移，保留一次性状态快照。基线 `2b891f4`，详见[详细修改说明书](USER2首次下降沿启动移位功能点详细修改说明书.md)。原版在 8 位和 33 位提前 CS 测试中均漏掉 OVERFLOW，新版通过 Icarus 8～33 位测试和 6 组双链偏斜对比。原有 USER1 实测波形连续扫描回放 192/192 正确。

Verilator 8/33 位定向测试、148/148 项边界组合和 CLI 离线 5/5 通过。Gowin 默认配置构建通过。同步桥 71 LUT、56 FF，含 RAM 控制器共 128 LUT、78 FF。整机 P&R 为 562 LUT、62 ALU、347 FF、9 BSRAM。系统时钟 Fmax 51.977 MHz，目标 27 MHz。本地交付目录为 `release/v0.0.8/`。单板验证结果见下节。一级采样和 Pause-DR 限制仍在。

### 2026-12-27 · v0.0.8 单板验证

使用 `v0.0.8`（`0b0ec7a`）的 `release/v0.0.8/project.fs`，SHA-256 为 `A86CE64BBB10E4054A51D079A88221649C9F0191C23E847DBA50933CC481DECA`。通过通道 0 在 Tang Nano 4K（GW1NSR-4C，ID `0x0100981B`）完成 SRAM Program and Verify，2.5 MHz，耗时 4.24 秒。未写 Flash。

运行 `script/test_tangnano4k_jtag_word_loader_board.ps1 -Bitstream release/v0.0.8/project.fs -Channel 0`。冒烟测试覆盖 8 个字，包括 `0x0000` 和 `0x3FFC`，读写及原值恢复通过，耗时 0.970 秒。随后 16 KiB 测试图样覆盖全 RAM，4096 个字逐字节回读一致，加载流程耗时 1.335 秒。HOLD、WRITE、READBACK、RESUME 分别读到 `0x10`、`0x30`、`0x10`、`0x00`。

追加 USER2 对齐测试。分别在 HOLD、`SET_ADDR(3)` 引发地址错误、再次 HOLD 清错、设置地址 0 后进入 WRITE 模式（不发数据）、恢复 SERV 后，选择 USER2 并分 8 批连续读取，每批 32 个完整 8 位 DR 帧。五组依次为 `0x10`、`0x12`、`0x10`、`0x30`、`0x00`，共 1280/1280 与预期相符。地址错误时 bit 1 保持为 1，未错移到 bit 0。未在板上强制产生 OVERFLOW=1 或人为控制 CS 偏斜。标称 TCK 1 MHz，未测物理频率或亚稳态。结束时 SERV 已恢复，RAM 留有全量测试图样。

日志保存在 `build/jtag_word_loader_cli_logs/board-{program,smoke,load,user2}-20261227-002101.log`。

### 2026-12-27 · v0.0.9 保持位宽的资源优化

基线 `be8af96`。合并 RAM 地址步进与请求译码，移除同步桥内重复的溢出报告连接。16 位字地址计数器和所有接口位宽不变。Loader 综合由 128 LUT、78 FF 降至 120 LUT、77 FF。整机 P&R 537 LUT、346 FF、62 ALU、9 BSRAM。系统 Fmax 从 51.977 降至 37.752 MHz，满足 27 MHz。详见[详细说明与验证记录](等位宽RAM地址与请求控制优化功能点详细修改说明书.md)。

RAM 控制器 4 组等价检查、同步桥忙时提交检查、8 组固定 16 位容量边界对比、Verilator 148/148、CLI 5/5、USER1 波形回放 192/192 均通过。交付件在 `release/v0.0.9/`，尚未上板。后续验证末字保护、USER2 状态与全 RAM 下载读回。一级输入采样和 Pause-DR 限制不变。

### 2026-12-28 · v0.0.10 命名构建配置

基线 `b4d811f`。将 v0.0.9 的 11 个实际参数保存到 [ver1.psd1](../script/config/ver1.psd1)。默认构建使用 ver1，新增配置只需复制数据文件并修改参数。支持 `-Config`、`-ShowConfig` 以及原有命令行覆盖。构建和交付目录均有 `build_config.json`，路径规则见 [README](../README.md)。未修改 RTL。

默认无参构建在 `build/ver1/20261228-153216-312/tangnano4k/` 完成，交付至 `release/v0.0.10/`。与 v0.0.9 相比，42 个工程源文件、Gowin Tcl、工程文件和资源 XML 相同，38 个工程引用有效。位流仅第 19 行创建时间注释不同。Loader 为 120 LUT、77 FF，整机 P&R 为 537 LUT、346 FF、62 ALU、9 BSRAM。系统 Fmax 37.752 MHz，27 MHz 约束下 setup、hold 违规端点均为零。

离线配置回归与 CLI 5/5 通过。另在 `build/v010verify/` 内使用临时配置和命令行覆盖各构建一次，TCK 约束 0.8 MHz、1.25 MHz 分别生成 1250 ns、800 ns。两组文件独立交付，未覆盖默认位流。正式配置仅 ver1。未重新运行 RTL 仿真或上板，板测仍待进行。

### 2026-12-28 · v0.0.11 USER1 ver2

基线 `a1d26cc`，修改前标签 `pre-user1-ver2-v0.0.11`。默认仍为 ver1。[ver2](../script/config/ver2.psd1) 使用同步桥，USER1 扫描位数默认和最小均为 33，控制位移到 [0]，控制帧中 [1] 单独选择 SET_ADDR，读写数据在 [32:1]。详见[功能点说明](USER1_ver2帧格式与扫描长度功能点详细修改说明书.md)。CLI、冒烟和压力脚本共用帧编解码。板测脚本从配套清单取协议与位数。

在 Gowin Education V1.9.11.03 下，三组均使用 SERV W=4、CSR=0、COMPRESS=0、USER2=8、字地址宽 16、系统时钟 27 MHz，TCK 约束 1 MHz。前 3 个资源列为综合层级 LUT/FF，桥列不含 RAM 控制器。整机列来自 P&R。

| 配置 | 桥和扫描 | RAM 控制器 | jtag_loader | 整机 LUT/FF | CLS | sys_clk Fmax |
|---|---:|---:|---:|---:|---:|---:|
| ver1 33 位 | 69/56 | 57/21 | 126/77 | 545/346 | 416 | 43.166 MHz |
| ver2 33 位 | 70/56 | 53/21 | 123/77 | 546/346 | 425 | 42.678 MHz |
| ver2 40 位 | 70/63 | 53/21 | 123/84 | 553/353 | 429 | 48.071 MHz |

三组均为 62 ALU、9 BSRAM，setup 和 hold 违规端点均为零。一级输入采样的 CDC 风险和 Pause-DR 限制不变。相比 v0.0.10，新 ver1 的桥和控制器分别增加 2、4 LUT，FF 不变。Yosys 对前后版本同步 IP（包含 RAM 控制器）执行等价检查，USER2=8 和 33 各通过 477/477、529/529 个检查点。仅凭资源报告无法将 LUT 映射差异归因于具体语句。

Verilator 5.055 与 WinLibs g++ 16.2.0 通过 296/296 例。对 (协议, USER1, USER2) 的 (1,33,8)、(2,33,8)、(2,33,33)、(2,40,8)，各覆盖 1～37 ns 和两种合法撤销时序。日志在 `build/v011_test_*/matrix_summary.log`。Icarus 另覆盖 34 和 65 位，7 组通过。配置回归、CLI 8/8 通过。使用替身验证板测脚本的参数传递、旧清单兼容和冲突拒绝，未连接板卡。ver2 的 TDO 末位和长帧仍待 BL702 实板确认。

本地构建位于 `build/v011_ver1/`、`build/v011_ver2/` 和 `build/v011_long/` 的 tangnano4k 子目录。交付位于 `release/v0.0.11/`、其下 `configs/ver2/` 和 `configs/ver2/custom-20261228-182150-736/`。各工程 38 个引用均有效，位流、综合资源 XML 和工程源码已与构建目录逐一比对。

### 2026-12-29 · v0.0.12 ver2 写地址串行装载

基线 `4aa3140`，修改前标签 `pre-ver2-serial-address-v0.0.12`。ver2 使用原帧格式，默认在帧 [26:11] 的 16 个数据下降事件将 TDI 直接移入字地址寄存器。Update-DR 校验完整地址，不再并行装载。ver1 仍为默认配置。设计和边界见[串行装载说明](ver2写地址串行装载功能点详细修改说明书.md)。

Gowin Education V1.9.11.03，Tang Nano 4K，SERV W=4、CSR=0、COMPRESS=0、USER2=8、字地址宽 16、系统时钟 27 MHz、TCK 约束 1 MHz。桥和扫描、RAM 控制器、jtag_loader 取自综合层级报告，整机数据取自 P&R。

| 配置 | 桥和扫描 LUT/FF | RAM 控制器 LUT/FF | jtag_loader LUT/FF | 整机 LUT/FF | CLS | sys_clk Fmax |
|---|---:|---:|---:|---:|---:|---:|
| ver1 33 位 | 69/56 | 57/21 | 126/77 | 545/346 | 416 | 43.166 MHz |
| ver2 33 位 | 84/61 | 56/21 | 140/82 | 572/351 | 440 | 48.984 MHz |
| ver2 40 位 | 83/68 | 54/21 | 137/89 | 559/358 | 430 | 43.143 MHz |

三个构建均为 62 ALU、9 BSRAM，setup 和 hold 违规端点均为零。相对 v0.0.11 同配置 ver2 33 位，同步桥增加 14 LUT、5 FF，RAM 控制器增加 3 LUT、0 FF。新增 5 FF 用于串行位置计数。整机增加 26 LUT、5 FF、15 CLS。ver1 同步 IP 对 v0.0.11 的 Yosys 等价检查通过，USER2=8/33 分别为 522/522、574/574 个检查点，ver1 位流仅创建时间注释不同。

Icarus 完整用例 10 组通过。另用定向测试覆盖字地址宽 1～22 位与扫描长度 33、65 的 44 种组合，通过对齐、越界、末字寻址与写入、回绕保护检查。RAM 控制器独立测试先串行装入字节地址 0x28D4，再刻意给出不同的并行地址 0x000004，Update 后仍为 0x28D4。定向测试文件在 `build/v012_checks/`。本机运行 Icarus 时需让 OSS CAD Suite 的 bin 和 lib 目录优先于 WinLibs，反向排序时 vvp 曾返回 0xC0000005。Verilator 模型运行时则优先用 WinLibs。

Verilator 通过 296/296 例。对 (协议, USER1, USER2) 的 (1,33,8)、(2,33,8)、(2,33,33)、(2,40,8) 分别覆盖 1～37 ns 与两种撤销时序，每次检查实际字地址、移位次数和 RAM 边界。默认 W=16 的每组 ver2 有 14 个被接收的 SET_ADDR，共 224 次移位，ver1 为零。日志见 `build/v012_test_*/matrix_summary.log`。另用 Python CLI 的 MPSSE 命令还原 TDI，在 Icarus 中对 33、40 位各回放 98 帧，分别写入 16 个分散地址并逆序读回，数据全部匹配。异步接线示例展开通过。

交付在 `release/v0.0.12/` 及其 `configs/ver2/`、`configs/ver2/custom-20261229-171740-589/` 中。对应构建位于 `build/v012_ver1/`、`build/v012_ver2/`、`build/v012_long/` 下的 tangnano4k 目录。每份工程均有 38 个有效引用，已逐一比对工程源文件、位流和综合资源 XML。未上板。一级输入采样风险及连续扫描要求不变。

独立 RAM 控制器、读回链路 Verilator 仿真、CLI 离线测试 8/8 及构建配置回归均通过，日志位于 build/v012_test_extra/。

### 2026-12-29 · v0.0.13 ver2 地址计数复用和串行进位

基线 `c837ea8`，修改前标签 `pre-ver2-split-address-v0.0.13`。[设计说明](ver2低五位计数复用与高位串行进位功能点详细修改说明书.md)记录了扫描计数和进位时序。ver1 仍为默认配置。ver2 用字地址低 5 位计数，高位串行装载，低位在 Update 时写回。低位加一需要 1 拍，溢出额外用 W−5 拍旋转高位，默认额外 11 拍，27 MHz 下约 407 ns。W≤5 全部并行处理。进位期间 BUSY 有效，地址中间值不发起总线访问。

Gowin Education V1.9.11.03，Tang Nano 4K，SERV W=4、CSR=0、COMPRESS=0、USER2=8、16 位字地址，系统时钟 27 MHz、TCK 约束 1 MHz。模块资源取自综合层级，整机数据取自 P&R。

| 配置 | 桥和扫描 LUT/FF | RAM 控制器 LUT/FF | jtag_loader LUT/FF | 整机 LUT/FF | CLS | sys_clk Fmax |
|---|---:|---:|---:|---:|---:|---:|
| ver1 33 位 | 69/56 | 57/21 | 126/77 | 547/346 | 422 | 43.681 MHz |
| ver2 33 位 | 79/57 | 53/23 | 132/80 | 556/349 | 435 | 50.068 MHz |
| ver2 40 位 | 80/64 | 54/23 | 134/87 | 556/356 | 427 | 46.144 MHz |

三组整机均为 62 ALU、9 BSRAM，setup 和 hold 违规端点均为零。与 v0.0.12 同配置 ver2 33 位比较，桥和扫描 −5 LUT、−4 FF，RAM 控制器 −3 LUT、+2 FF，JTAG 共 −8 LUT、−2 FF。独立计数器省 5 FF，扫描状态增加 1 FF，旋转和进位共增加 2 FF。整机 −16 LUT、−2 FF、−5 CLS。ver1 的 JTAG 用量不变，整机 +2 LUT、+6 CLS。Yosys 对两版 ver1 同步 IP 做等价检查，因扫描状态位数变化先优化并拆分向量，USER2 为 8/33 位时分别证明 523/523、575/575 个检查点。

Icarus 通过 11 组完整扫描回归、W=1～22 与 N=33、65 的 44 个定向组合及异步接线示例展开。独立控制器测试检查 49,343 次递增，覆盖低位单拍、高位逐位进位、完整回绕与重新设址。另在写 ACK 导致的 0x7C→0x80 旋转期间送入 SET_ADDR，确认整帧丢弃、置 OVERFLOW，下一笔仍写 0x80。定向仿真文件与日志位于 `build/v013_checks/`。

三套工程分别位于 `build/v013_ver1/`、`build/v013_ver2/`、`build/v013_long/` 下的 tangnano4k 目录，交付到 `release/v0.0.13/`、其下 `configs/ver2/` 和 `configs/ver2/custom-20261229-174014-338/`。各自 38 个工程引用均有效，工程源码、综合资源 XML、位流与构建目录逐项匹配。未上板，一级采样 CDC 风险与连续扫描要求不变。

Verilator 5.055 与 WinLibs g++ 16.2.0 时序回归 296/296 通过。按 (协议, USER1, USER2) 的 (1,33,8)、(2,33,8)、(2,33,33)、(2,40,8) 分别验证 1～37 ns 和两种撤销时序。每个 ver2 用例核对 198 次高位地址移入、6 次串行加一。RAM、读回单元、CLI 8/8、构建配置测试通过，日志在 build/v013_test_*/matrix_summary.log 与 build/v013_test_extra/。

### 2026-12-29 · v0.0.13 原生网表 LUT 复核

正式版本 `7242d82`，本地实验记录 `8d58a97`（`exp/jtag_v013_netlist_20261229`）。在 ver1 和 ver2 的 33 位构建 Tcl 中临时加入 `set_option -gen_verilog_sim_netlist 1`，运行 `run syn` 和 `run pnr`。Gowin Education V1.9.11.03 的 `impl/pnr/project.vo` 可读，`impl/gwsynthesis/project.vg` 仍有保护标记。重新构建的两份综合资源 XML 均与对应正式交付件相同，位流仅第 19 行创建时间注释不同。正式构建脚本保持原样。

按 `jtag_loader` 下 LUT1～LUT4 实例计数，从各目的端反向追踪组合逻辑。下表按用途分组，每个 LUT 只计一次。前两行只计分别用于高位、低位地址 D 输入的 LUT。第三行包含仅服务于地址寄存器、地址有效位、旋转和进位寄存器的其余 LUT，包括这些端点之间的共享逻辑。跨组共享的 LUT 归在最后一项。此分组与综合报告的模块层级是两种统计口径，不能相加。

| 用途 | ver1 LUT | ver2 LUT | 变化 |
|---|---:|---:|---:|
| 字地址 [15:5] D 输入独占 | 20 | 1 | −19 |
| 字地址 [4:0] D 输入独占 | 7 | 10 | +3 |
| 地址控制及组内共享 | 9 | 23 | +14 |
| 扫描状态寄存器独占 | 4 | 11 | +7 |
| 其他及跨组共享 | 86 | 87 | +1 |
| JTAG 合计 | 126 | 132 | +6 |

ver2 的字地址 [14:5] 由相邻高一位 FF 的 Q 直连 D，共用时钟使能。bit 15 由一个 LUT4 驱动，INIT 为 `16'h3CAA`。高位路径减少的 19 LUT 包括加法与选择逻辑。前三行合计从 36 降至 34 LUT。此前所说的其他逻辑增加 25 LUT 是高位 D 输入独占部分之外的差额，不能解释为新增了 25 个独立控制 LUT。

两版均未发现常量输出、单输入直通或反相、输出无负载、相同输入与真值表完全重复的 JTAG LUT。此检查不能排除更复杂的逻辑冗余。整机 P&R 从 547 增至 556 LUT，422 增至 435 CLS，不能将整机差值全部归因于 JTAG。

### 2026-12-29 · v0.0.14 ver2 扫描与地址控制优化

起点 `e50c54c`，修改前标签 `pre-ver2-control-v0.0.14`。见[详细说明](ver2扫描及地址控制优化功能点详细修改说明书.md)。独立实验记录 `f6c6061`，标签 `exp/jtag_ctrl_v014_20261229`。

ver2 字地址宽度 W>5 时，SHIFT、FIRST、SECOND、ADDR 依次编码为 4、7、6、5，最高位直接表示移位阶段。低五位溢出后，旋转中的 `address_valid` 存储进位反相，省去独立进位 FF。遇到第一个 0 后进位清除，仍转满 W−5 拍。全 1 回绕后有效位保持 0。整个旋转期间由 `serial_busy` 阻断访问。保留 SET_ADDR 的优先级和忙时整帧丢弃。另一候选虽为 122 LUT，但允许启动装载与高位旋转同拍更新，并放宽 Capture 忙判断，未采用。

Gowin Education V1.9.11.03，Tang Nano 4K，SERV W=4、CSR=0、COMPRESS=0，同步方案，USER2=8、字地址 16 位，sys_clk 27 MHz、TCK 1 MHz。使用 `script/build_tangnano4k_jtag_word_loader.ps1` 分别指定 `-Config ver1`、`-Config ver2`，40 位另加 `-JtagUser1ScanWidth 40`。前三列资源为综合层级，整机为 P&R。

| 版本与配置 | 桥和扫描 LUT/FF | RAM 控制 LUT/FF | JTAG LUT/FF | 整机 LUT/FF | CLS | sys_clk Fmax |
|---|---:|---:|---:|---:|---:|---:|
| v0.0.13 ver2 33 位 | 79/57 | 53/23 | 132/80 | 556/349 | 435 | 50.068 MHz |
| v0.0.14 ver2 33 位 | 74/57 | 50/22 | 124/79 | 554/348 | 423 | 52.171 MHz |
| v0.0.14 ver1 33 位 | 69/56 | 57/21 | 126/77 | 547/346 | 422 | 43.681 MHz |
| v0.0.14 ver2 40 位 | 80/64 | 52/22 | 132/86 | 559/355 | 429 | 52.685 MHz |

三组新构建均为 62 ALU、9 BSRAM，setup/hold 违规端点均为 0。ver1 与上一版相同。40 位相对上版 JTAG 减少 2 LUT、1 FF，整机增加 3 LUT、2 CLS，减少 1 FF。整机与局部资源变化不能互相代替。33 位 ver2 综合仍有 SERV 相关 EX1998、EX3791、EX3858、NL0002 告警。

沿用上节布线网表分组，33 位 ver2 高位地址 D 输入独占 1→1，低位 10→9，地址控制及组内共享 23→21，扫描状态独占 11→10，其他及跨组共享 87→83。合计 132→124 LUT。实验网表对应的综合资源 XML 与正式结果相同，位流仅第 19 行时间注释不同。高位十条 FF 直连保留。三份发布工程各检查 38 条文件引用，核对修改过的 RTL、位流与资源报告。

- Verilator 同步桥按 (协议, USER1, USER2) 运行 (1,33,8)、(2,33,8)、(2,33,33)、(2,40,8)，每组 37 种延迟 × 2 种撤销时序，296/296 通过。RAM、连续读、CLI 8 项及构建配置回归通过。
- Icarus 检查 W=1～22 共 49,343 次递增、33/65 位共 44 组地址边界、旋转期间拒收和 W=5/6/12/16/22 共 10 组完整扫描。异步示例仅编译检查。
- Yosys 对照 v0.0.13，ver1 的 USER2=8/33 分别证明 526/578 个等价点。ver2 用临时对照模块映射状态编码、旋转进位和有效位，在 (W,N,USER2,DEBUG) 为 (16,33,8,0)、(22,65,33,1)、(6,40,8,0) 时检查复位和单步等价。假设旋转中不会绕过地址启动直接提交 SET_ADDR，符合完整扫描规则。该检查不覆盖任意畸形帧。
- 本地验证输出在 `build/v014_checks/`、`build/v014_test*/`，交付目录为 `release/v0.0.14/`。未上板，未推送。

### 2026-12-29 · v0.0.15 默认使用优化后的 ver2

基线 `d6dd31c`，修改前标签 `pre-default-ver2-v0.0.15`。见[默认配置切换说明](ver2默认配置切换功能点详细修改说明书.md)。同步 IP、Gowin 前端、板级顶层、构建、同步仿真和主机默认选择 ver2。USER1 为 33 位，USER2 为 8 位，字地址为 16 位。保留 16 KiB RAM。异步 IP 和独立 RAM 控制器继续兼容 ver1。

- 运行 `./script/build_tangnano4k_jtag_word_loader.ps1` 即生成默认工程，位流位于 `release/v0.0.15/project.fs`。该次无参数构建目录为 `build/ver2/20261229-201122-748/tangnano4k/`。
- `-JtagWordAddrWidth 22` 仅覆盖本次构建。交付件位于 `configs/ver2/custom-20261229-200838-372/`。显式 `-Config ver1` 写入 `configs/ver1/`。以上目录均相对于本版交付根目录。
- 新版 Python 下载、冒烟和压力测试操作旧 ver1 位流时需指定 `--config ver1`。板测脚本优先使用清单，旧清单缺少协议字段时按 ver1 处理。若无清单，旧位流需显式指定 `-Config ver1`。

Gowin Education V1.9.11.03，Tang Nano 4K，系统时钟 27 MHz、TCK 约束 1 MHz，SERV W=4、CSR=0、COMPRESS=0。JTAG 数据来自综合层级，整机数据来自 P&R。

| 配置 | 桥和扫描 LUT/FF | RAM 控制 LUT/FF | JTAG LUT/FF | 整机 LUT/FF | CLS | sys_clk Fmax |
|---|---:|---:|---:|---:|---:|---:|
| 默认 ver2，16 位 | 74/57 | 50/22 | 124/79 | 554/348 | 423 | 52.171 MHz |
| ver2，22 位 | 75/57 | 50/28 | 125/85 | 545/354 | 430 | 48.498 MHz |
| ver1，16 位 | 69/56 | 57/21 | 126/77 | 547/346 | 422 | 43.681 MHz |

三组均为 62 ALU、9 BSRAM，setup 和 hold 违规端点均为 0。每份交付工程的 38 个文件引用有效，资源报告和位流与构建目录一致。逐组对比 v0.0.14，综合资源 XML 一致，位流仅第 19 行时间注释不同。FuseSoC 仍提示跨目录引用将被弃用，Gowin 仍有四项 SERV 相关告警。

Verilator 运行默认 ver2、ver1、ver2 配 33 位 USER2、ver2 配 40 位 USER1，每组 74 种时序，296/296 通过。RAM、连续读、CLI 9 项及构建配置回归通过。Icarus 额外检查完全省略同步 IP 参数的实例，确认默认按 ver2、33 位、16 位字地址工作。

离线板测以替身代替编程器和主机，覆盖默认路径、旧清单、无清单、显式覆盖、协议和位宽冲突、构建目录清单、22 位字地址和 40 位扫描，共 9 项通过。Icarus 以默认参数和 22 位字地址分别仿真，均通过边界、串行进位和连续读检查。验证输出在 `build/v015_checks/` 和 `build/v015_test*/`。未上板，未推送。
