# 等位宽 RAM 地址与请求控制优化功能点详细修改说明书

2026-12-27，目标 v0.0.9，基线 `be8af96`，修改前标签 `pre-loader-area-v0.0.9`。

## 边界

保持字地址参数与实际计数器均为 16 位（默认配置），不按 RAM 容量缩位。保留 24 位字节地址、32 位 Wishbone-like 数据及地址端口、USER1 33 位、USER2 默认 8 位及全部可配置范围。保留一级输入采样、USER2 首次下降事件后启动移位、快照、忙时丢弃新帧及错误报告。基线同步桥为 71 LUT、56 FF，RAM 控制器 57 LUT、22 FF，整机 P&R 为 562 LUT、62 ALU、347 FF、9 BSRAM。

## 实现方案

1. 合并读 Capture、写 ACK 和非延迟读 ACK 的地址递增条件，共用一处完整的字地址加一逻辑。比较独立全一检测和直接使用加法进位两种写法。读 ACK 在延迟模式只标记待递增，Capture 消耗一次，SET_ADDR 可覆盖该次递增。ERR 优先于 ACK。非法 SET_ADDR 保留原来的地址引脚值和禁止访问规则。
2. 复用地址装载、对齐和范围判断，分开处理请求、挂起和响应。保留请求同拍发起、挂起期间地址与载荷稳定、ACK/ERR 结束请求、非对齐及越界不发起总线访问。保留独立控制器和异步版的溢出脉冲。
3. 检查同步桥已在 Capture 丢弃忙帧后，能否移除不会被触发的重复溢出报告路径。只有在能验证挂起期间不提交 token、且保留所有合法错误报告的情况下才采用。
4. 仅采用在相同配置下确有收益的实现。比较 LUT、ALU、FF 与系统频率，不把换成更多 ALU 或缩位当作节省。

## 验证

在修改前后的同步桥上检查 16 KiB 末字读写、跨界、非法 SET_ADDR、读 Capture 后递增、重新寻址及 RAM 零地址保护。验证非二次幂容量和 16 位计数器跨 `0x3FFFC` 禁止回绕。检查 16 KiB 的最后一次写 ACK 后总线空闲地址为 `0x4000`。对比 RAM 控制器新旧输出，覆盖带缓存、直通、两种读递增和 ACK/ERR 同拍。执行定向 Verilator、USER2 8/33 位边界、CLI 离线回归及 USER1 连续实测波形回放。

默认构建使用 27 MHz 系统时钟，标称 1 MHz TCK，SERV 宽度 4，CSR、压缩、调试关闭。分别记录综合层次和整机 P&R，实板另行验证。

## 实施结果

保留原有 `reg [WORD_ADDR_WIDTH-1:0] word_address`，同步桥仍将 `WORD_ADDR_WIDTH` 原样传给控制器。16 KiB 配置下，最后一字 `0x3FFC` 写 ACK 后总线空闲地址为 `0x4000`，再次请求被拦截。容量足够大时可以访问到 16 位字地址对应的 `0x3FFFC`，进位后有效标志清零。早期缩位对照不用于本版。

合并地址步进和请求译码后，Loader 为 126 LUT、78 FF。同步桥在忙时接收到新的 USER1 Capture 就置 sticky OVERFLOW 并进入 SCAN_DROP，直至 Update 不再提交该帧。RAM 控制器只有在请求已挂起又收到第二个 token 时才产生局部溢出脉冲。同步路径去掉了该脉冲到 BUSY 和 sticky 位的重复连接，节省 1 FF。异步路径和独立 RAM 控制器继续输出并使用原有脉冲。新增断言检查忙时不得有二次提交。

| 项目 | v0.0.8 | v0.0.9 | 变化 |
|---|---:|---:|---:|
| 同步桥本层，综合 LUT / FF | 71 / 56 | 67 / 56 | −4 / 0 |
| RAM 控制器，综合 LUT / FF | 57 / 22 | 53 / 21 | −4 / −1 |
| Loader 合计，综合 LUT / FF | 128 / 78 | 120 / 77 | −8 / −1 |
| 整机 P&R LUT / FF | 562 / 347 | 537 / 346 | −25 / −1 |
| 整机 P&R ALU / BSRAM | 62 / 9 | 62 / 9 | 不变 |
| 系统 Fmax | 51.977 MHz | 37.752 MHz | 满足 27 MHz |

另测直接取加法进位的写法，Loader 为 123 LUT、77 FF，整机 541 LUT，最终保留独立的全一检测。两版工程 `src/` 仅 RAM 控制器和同步桥有差异。综合 XML 显示 `system` 子树从 432 变为 415 LUT，故整机减少的 25 LUT 中只有 8 个归于 Loader。SERV 源码、配置和存储规模均未变。

Gowin Education V1.9.11.03 报告 setup 和 hold 违规端点均为 0。新版最慢的系统路径在 SERV 的 `decode/funct3_1_s1/Q` 至 `rf_ram_if/wdata0_r_4_s0/D`，数据延迟 26.088 ns，setup 余量 10.549 ns。两版最慢的系统路径都在 SERV 译码至寄存器堆写数据之间。频率变化来自本次整机实现，不能据此推断 JTAG 的最高频率。未重新测量一级采样的跨域可靠性。

## 回归与复核

- Icarus 用同一份同步桥 bench 比较两版。地址宽度固定为 16，容量分别为 512 B、8、12、16、32、64、256、512 KiB。8 组日志逐字节相同。检查了末地址、越界禁止 CYC、首字保护、重新寻址和读写递增。独立 RAM bench 通过。
- Yosys 0.71 对基线和新版 RAM 控制器运行 `equiv_make`、`equiv_simple`、`equiv_induct` 和 `equiv_status -assert`。16 KiB、16 位字地址下，`BUFFER_READ_DATA` 和 `DEFER_READ_ADDRESS_INCREMENT` 各取 0、1 的 4 种组合全部等价。
- Yosys 以全零初始状态做时序归纳。假定处于 SCAN_SHIFT 时不从其他指令新切入 USER1，证明挂起期间不会再次提交 token，RAM 控制器的溢出脉冲始终为零。该结论以正常的 IR 选择顺序为前提，不覆盖非法切换或亚稳态。脚本、插入断言的副本及日志保存在本地 `build/v009_check/`。
- Verilator 5.055、WinLibs g++ 16.2.0 运行 USER2 8/33 位定向测试。捕获延迟 1～37 ns、末位撤销模式 0/1，合计 148/148 通过。CLI 离线 5/5 通过。原有连续 USER1 33 位波形回放 48 帧 × 4 相位全部通过。
- 构建目录 `build/v009_fixed/tangnano4k/`，交付目录 `release/v0.0.9/`。工程 38 条引用均有效，交付 RTL 与工作树相同。位流 SHA-256 为 `3BBCCAD2954B31965647EA85FEF21775D7C062137732ACC917B815D98EA6A6C4`。未上板。

复核命令在工程根目录执行，构建需使用新的输出目录。

```powershell
foreach ($width in 8,33) {
    .\script\test_jtag_user1_word_loader_sync.ps1 -User2ScanWidth $width -OutputDir "build\v009_fixed$width"
}
.\script\build_tangnano4k_jtag_word_loader.ps1 -OutputDir build/v009_fixed/tangnano4k -JtagTckSync 1 -JtagWordAddrWidth 16 -SysClockMHz 27 -JtagTckMHz 1 -ServWidth 4 -JtagUser2ScanWidth 8
```
