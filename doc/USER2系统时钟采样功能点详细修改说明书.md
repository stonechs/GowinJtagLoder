# USER2 系统时钟采样功能点详细修改说明书

2026-12-14，v0.0.5。正式基线为 `ff1b2e8`，修改前标签为 `pre-user2-sysclk-v0.0.5`。移植 `288d0ca` 的 USER2 系统时钟采样设计，保留正式版的单缓冲、命令和状态定义。实验基线上另有逐 token ACK，正式版不引入该功能或分层测量用模块。

## 实现和接口

- 只修改默认同步路径。USER2 复用 USER1 的 TCK 边沿检测、TDI 和 Capture/Shift 两级同步。新增 USER2 选择两级同步及一位扫描有效标志。移除 TCK 域状态双级同步、扫描寄存器和 Capture 历史标志，改在系统时钟域存储扫描寄存器。
- 同步后的 USER2 选择和 Capture/Shift 首次同时有效时一次性装载状态。后续 TCK 上升事件右移，低位先出。任一条件撤销时清除扫描有效标志，下一帧重新捕获。GW_JTAG 在 TCK 下降沿采样 TDO，系统域必须在此前完成装载或移位。
- 常规状态 bit 7 仍为零。33 位诊断模式保留原 USER1 高 25 位和 Update 跟踪位。USER1 忙时也可读 USER2 状态，当前帧保持捕获值。主机继续按原协议批量传输。其他 TCK 频率需重新评估采样裕量。

## 验收

- Verilator 在 27 MHz 系统时钟、1 MHz TCK 下按实际 8 或 33 位长度检查 USER2，覆盖连续扫描、首末位、忙时溢出和帧内 RAM ACK 导致状态变化，复测 USER1 读写与末位接收。
- 使用与正式基线相同的 Tang Nano 4K 工程配置，SERV 宽度 4，关闭 CSR、压缩与调试，USER2 宽 8，word 地址宽 16。核对综合层级、布局布线、时序报告和交付工程。ACK 实验的资源差值不作为正式版验收门槛。
- 交付目录为 `release/v0.0.5/`。单板验证另行执行。

## v0.0.5 验证结果

正式基线同步桥为 73 LUT、77 FF，RAM Controller 为 55 LUT、22 FF。新版本同步桥为 73 LUT、65 FF，RAM Controller 为 54 LUT、22 FF。整机 P&R 从 561 LUT、62 ALU、368 FF 变为 561 LUT、62 ALU、356 FF，BSRAM 均为 9。各阶段映射会影响 LUT 归属。

8 位和 33 位 Verilator 定向测试通过。额外 12 个合法 Capture 延迟及末位边界组合通过，CLI 离线测试 5/5 通过。Gowin 27 MHz、TCK 1 MHz、SERV_WIDTH=4、USER2=8 的综合和 P&R 通过。位流 SHA-256 为 7F181B6DD70C344EE24729E1B70321023657E51637845FC798941451A3E0CEDD。尚未上板验证 TDO 时序或下载速度。
