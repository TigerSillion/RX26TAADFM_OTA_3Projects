# RX26T：把 Boot 和 App 拼成镜像，离真正 OTA 还有几步？

[English version](README.en.md)

如果两个 CS+ 工程分别链接在 Flash 的不同位置，怎样合并成同一份镜像？更容易踩坑的问题是：镜像大小正确、链接没有报错，上电后是不是一定会跑 App？

这个仓库 RX26TAADFM_OTA_3Projects 正适合用来理解：**链接地址、文件偏移和 MCU 复位入口是三件不同的事**。目前实际有两个可识别的工程目录 Boot/App，以及 PC 侧合并脚本和成品镜像；没有第三个独立工程目录，也没有实现完整 OTA 的下载、Flash 更新和跳转逻辑。把它当作固件布局和拆分/合并的实验，比当成一套已经可升级的产品更准确。

最有意思的是：仓库中两个同名 merged_boot_app.bin 都是 96 KiB，却有 **12,847 个字节位置不同**，最后四字节指向的复位地址也不一样。如果你也遇到过名字和长度都正确的固件却无法启动，下面的排查过程值得一看。

## 1. 先找真正参与链接的文件

| 文件 | 职责 |
|---|---|
| [Boot.mtpj](RX26TAADFM_OTA_Boot/RX26TAADFM_OTA_Boot.mtpj) / [Boot.scfg](RX26TAADFM_OTA_Boot/RX26TAADFM_OTA_Boot.scfg) | Boot 工程和 Smart Configurator 设置 |
| [App.mtpj](RX26TAADFM_OTA_App/RX26TAADFM_OTA_App.mtpj) / [App.scfg](RX26TAADFM_OTA_App/RX26TAADFM_OTA_App.scfg) | App 工程和外设设置 |
| [Boot Bin 链接命令](RX26TAADFM_OTA_Boot/Bin/RX26TAADFM_OTA_Boot.clnk) / [App Bin 链接命令](RX26TAADFM_OTA_App/Bin/RX26TAADFM_OTA_App.clnk) | 固定链接地址、将 ABS 导出为指定范围的裸 BIN |
| [Boot Bin MAP](RX26TAADFM_OTA_Boot/Bin/RX26TAADFM_OTA_Boot.map) / [App Bin MAP](RX26TAADFM_OTA_App/Bin/RX26TAADFM_OTA_App.map) | 每个 section/符号的实际落点 |
| [Srec_bin_RX26TAA_OTA.bat](Srec_bin_RX26TAA_OTA.bat) | 调用 SRecord 合并两个 BIN，原文件采用本机绝对路径 |
| [根目录镜像](merged_boot_app.bin) / [App/Bin 中另一个同名镜像](RX26TAADFM_OTA_App/Bin/merged_boot_app.bin) | 本文逐字节复核的历史构建产物 |
| [Boot DefaultBuild MOT](RX26TAADFM_OTA_Boot/DefaultBuild/RX26TAADFM_OTA_Boot.mot) / [App DefaultBuild MOT](RX26TAADFM_OTA_App/DefaultBuild/RX26TAADFM_OTA_App.mot) | 另一类带地址的历史输出 |

目录中的 R5F526TAAxFM.001、App 的 trash、顶层旧 resetprg.c 和 vecttbl.c 保留作历史对照；两个 .mtpj 指向实际启动文件 src/smc_gen/r_bsp/mcu/all/resetprg.c 和 src/smc_gen/r_bsp/mcu/rx26t/vecttbl.c。只看根目录的旧启动代码，容易得出与 MAP 不一致的结论。

## 2. 硬件与工具版本：两个工程并不完全一样

两个 .scfg 均指定 R5F526TAAxFM。按 [mcu_info.h](RX26TAADFM_OTA_App/src/smc_gen/r_bsp/mcu/rx26t/mcu_info.h)、[Boot BSP](RX26TAADFM_OTA_Boot/src/smc_gen/r_config/r_bsp_config.h) 和 [App BSP](RX26TAADFM_OTA_App/src/smc_gen/r_config/r_bsp_config.h) 中 package=0x8/memory=0xA，目标为 RXv3 核心、64-pin LFQFP，256 KiB Code Flash、48 KiB RAM、16 KiB Data Flash。两边 BSP_CFG_CODE_FLASH_BANK_MODE=1（源码注释明确为 Linear），不是 Dual。均使用生成 BSP 启动（STARTUP_DISABLE=0）；也都没有开启专门 Bootloader Project 设置（BOOTLOADER_PROJECT=0）。

| 配置 | Boot | App |
|---|---:|---:|
| CS+ 项目版本（.mtpj） | 9.14 | 9.14 |
| CC-RX（Bin MAP/构建记录） | V3.05.00 | V3.02.00 |
| 随附 BSP 文档 | Rev.7.53 | Rev.7.53 |
| BSP_CFG_MCU_VCC_MV | 5000 mV | 3300 mV |
| 主振荡器 | 关闭，XTAL 参数 10 MHz | 关闭，XTAL 参数 20 MHz |
| PLL 源、倍频 | 16 MHz HOCO / 1 × 15 = 240 MHz | 16 MHz HOCO / 2 × 15 = 120 MHz |
| ICLK/PCLKA/PCLKC | 120 MHz | 120 MHz |
| PCLKB/PCLKD | 60 MHz | 60 MHz |
| FCLK/CFDCLK（按宏推算） | 60 MHz | 30 MHz |
| 用户栈/中断栈 | 0x1000 / 0x400 B | 0x400 / 0x200 B |
| 调试 | RX E2 Lite；SC 选择 FINE | RX E2 Lite；SC 选择 FINE |

以上时钟为按宏计算，不是实测。尤其两边 VCC、PLL 和 FCLK 设置不一致，不能把任何一边参数当作同一块板供电的依据；应独立核对实际硬件、电压和频率额定条件、复位与 FINE 连接。仓库没有板级原理图、连接照片或实测波形，不能猜 LED 接法和调试接头脚号。

参考：[r_bsp readme](RX26TAADFM_OTA_App/src/smc_gen/r_bsp/readme.txt) / [BSP 应用笔记](RX26TAADFM_OTA_App/src/smc_gen/r_bsp/doc/en/r01an1685ej0753-rx-bsp.pdf)。[Boot QualityReport](RX26TAADFM_OTA_Boot/QualityReport%28RX26TAADFM_OTA_Boot%2CBin%29.txt) 与 [App QualityReport](RX26TAADFM_OTA_App/QualityReport%28RX26TAADFM_OTA_App%2CBin%29.txt) 分别记录 2025-08-14 和 2025-10-05 的 Bin 链接成功（0 errors/0 warnings），不等于本次重编译或实板运行。

## 3. 为什么 0x16000 不是烧录地址？

![线性 Flash 地址与文件偏移](docs/images/flash-layout-zh.svg)

Bin 链接命令的 -start 指定 section 的绝对地址，而 -output=...bin=起止地址 指定裸 BIN 导出范围。Boot 的 PResetPRG 起点 FFFFE000，EXCEPTVECT 放 FFFFFF80，RESETVECT 放 FFFFFFFC；导出范围 FFFFE000–FFFFFFFF，-space=FF。App 的程序区起点 FFFE8000，导出范围 FFFE8000–FFFFDFFF，填充 FF。两个工程独立链接时都保留固定异常/复位向量，所以直接合并两份完整带地址 MOT 会有固定向量冲突；当前 App 裁剪固定向量，让 Boot 镜像提供最终向量。

| 范围（含首尾） | 大小/作用 |
|---|---|
| 0xFFFC0000–0xFFFE7FFF | 0x28000 = 160 KiB；在当前组合 BIN 之外，不代表已擦除或划作升级区 |
| 0xFFFE8000–0xFFFFDFFF | 0x16000 = 90,112 B = 88 KiB；App BIN |
| 0xFFFFE000–0xFFFFFFFF | 0x2000 = 8,192 B = 8 KiB；Boot BIN |
| 0xFFFFFF80–0xFFFFFFFB | 124 B；EXCEPTVECT |
| 0xFFFFFFFC–0xFFFFFFFF | 4 B；RESETVECT |

假设输出 BIN 第 0 字节映射至 App 起点：

    Boot 文件偏移 = 0xFFFFE000 − 0xFFFE8000 = 0x16000
    总大小        = 0x16000 + 0x2000 = 0x18000 = 98,304 B
    复位字偏移    = 0xFFFFFFFC − 0xFFFE8000 = 0x17FFC

这就是批处理 -offset 0x16000 的来源。**BIN 自身没有地址字段。** 若工具把 0x0 或 0xFFFC0000 当作文件基址，正确拼接的 96 KiB 也会落在错误地址。若之后确需在独立且可恢复的测试板上烧录，必须核对实际目标、地址映射、原有 Option setting 和擦除范围。

### MAP 里值得一看的数据

| 符号/section | Boot Bin（2025-08-14） | App Bin（2025-10-05） |
|---|---:|---:|
| PResetPRG / _PowerON_Reset_PC | 0xFFFFE000，0x56 B | 0xFFFE8000，0x56 B |
| C$VECT（INTB 表） | 0xFFFFE110–0xFFFFE50F | 0xFFFE8110–0xFFFE850F |
| _main | 0xFFFFE6AE，1 B | 0xFFFE86AE，0xF B |
| P 末端 | 0xFFFFFD5E | 0xFFFE9DAB |
| RAMDATA SECTION 总和 | 0x1CA8 B | 0x0EAA B |
| ROMDATA SECTION 总和 | 0x704 B | 0x704 B |
| PROGRAM SECTION 总和 | 0x1707 B | 0x1754 B |

Boot Bin 的 P 末端至固定向量之前还有 0xFFFFFF80−0xFFFFFD5F=0x221 B，不能据此认定以后可无条件使用的 Boot 空间，还要核对 section 对齐和增长。两份独立 RAM MAP 都从 0x00000004 起，**不能把 RAMDATA 相加当成共存 RAM 峰值**；未来交接必须重新定义栈、C 数据段与外设状态的归属。

## 4. 镜像合并成功，不代表 Boot 跳到 App

![复位向量和启动路径](docs/images/reset-paths-zh.svg)

.mtpj 对应的 [Boot BSP resetprg](RX26TAADFM_OTA_Boot/src/smc_gen/r_bsp/mcu/all/resetprg.c) / [App BSP resetprg](RX26TAADFM_OTA_App/src/smc_gen/r_bsp/mcu/all/resetprg.c) 设置 INTB 和 EXTB，初始化时钟、C runtime、RAM、BSP 中断回调和寄存器保护，做硬件初始化、设置 PSW，再进入 main。参看 [Boot 固定向量](RX26TAADFM_OTA_Boot/src/smc_gen/r_bsp/mcu/rx26t/vecttbl.c) / [App 固定向量](RX26TAADFM_OTA_App/src/smc_gen/r_bsp/mcu/rx26t/vecttbl.c)。

根目录合并 BIN 的最后四字节实为 00 E0 FF FF，小端解释为 0xFFFFE000。所以地址映射正确时 CPU 首次复位入口应为 Boot，而非位于 0xFFFE8000 的 App。

但是 [Boot main](RX26TAADFM_OTA_Boot/RX26TAADFM_OTA_Boot.c) 函数体为空，BSP 在 main 返回后提供禁止中断与无限循环路径。没有 App 跳转、完整性检查、Flash erase/program、上传协议、掉电恢复、Bank 切换等功能。

当前 [App main](RX26TAADFM_OTA_App/RX26TAADFM_OTA_App.c) 则设置 i_tet=100，启动 TMR，进入 while(1)。App Bin MAP 记录 _u8test=0x00000604、_i_tet=0x00000605，可以作为源码/MAP 对照点（重新构建地址可能不同）。

后续设计 Boot→App 时，不仅要考虑 PC：入口是否确实在校验过的空间？谁负责关闭/清理中断、切换 INTB/EXTB、栈、PSW、C 数据和外设状态？App 裁掉顶部固定向量后，当前 EXTB 仍指向 Boot 表，不能只搬 INTB；两个工程都带完整 BSP 初始化，并且时钟/电压参数不同，要先明确交接机制。这里并未实现或验证这些功能。

## 5. App 的 TMR：100 µs 是比较点，还是周期？

看 [App R_Systeminit](RX26TAADFM_OTA_App/src/smc_gen/general/r_cg_hardware_setup.c)：它初始化时钟、PORT 和 TMR。[PORT 配置](RX26TAADFM_OTA_App/src/smc_gen/Config_PORT/Config_PORT.c) 将 P00 设置为低电平、CMOS GPIO 输出；没有证明实际接了 LED。

[TMR 初始化/启动](RX26TAADFM_OTA_App/src/smc_gen/Config_TMR0_TMR1/Config_TMR0_TMR1.c) 让 TMR1 低 8 位计数溢出级联 TMR0 高 8 位。SC 选择组合 16-bit、PCLKB/2、比较 A 中断（vector 146、priority 15），B/溢出中断、A/D 触发、TMO 输出关闭。[宏值](RX26TAADFM_OTA_App/src/smc_gen/Config_TMR0_TMR1/Config_TMR0_TMR1.h) 为 TCORA=0x0BB7(2999)，TCORB=0x003B(59)。

    计数时钟 = 60 MHz / 2 = 30 MHz
    SC 输入 A = 100 µs → 100 µs × 30 MHz − 1 = 2999
    SC 输入 B = 2 µs   → 2 µs × 30 MHz − 1 = 59

真正的细节：生成代码选择 _00_TMR_CNT_CLR_DISABLE，比较 A 不自动清零。[CMIA0 ISR](RX26TAADFM_OTA_App/src/smc_gen/Config_TMR0_TMR1/Config_TMR0_TMR1_user.c) 用户体也为空。故 100 µs 是配置比较计数点，不是持续 100 µs 的周期。如果连续自由运行 16-bit 且不受其他操作影响，同值匹配理论上相隔 65536/30MHz≈2.18453 ms；首次匹配取决于初始计数和硬件规则。无实测波形，不能说已实现 10 kHz 中断或 LED 闪烁。

## 6. 同名 BIN 为何不能互换？

![历史镜像逐字节比较](docs/images/artifact-check-zh.svg)

本次离线读取已提交文件，解析 S-record/Intel HEX 的记录类型、地址、字节数和 checksum，比较裸 BIN。未执行板卡操作，未重新编译 CS+。

| 已提交产物 | 实际离线检查 |
|---|---|
| App/Bin/RX26TAADFM_OTA_App.bin | 90,112 B |
| Boot/Bin/RX26TAADFM_OTA_Boot.bin | 8,192 B，复位字 0xFFFFE000 |
| 根 merged_boot_app.bin | 98,304 B，与上述两个 BIN 拼接逐字节相同 |
| App/Bin/merged_boot_app.bin | 同为 98,304 B，但有 12,847 个偏移字节不同（App 6009、Boot 6838）；复位字 0xFFFC0000，在以 0xFFFE8000 为基址的文件之外 |
| Boot DefaultBuild [完整 MOT](RX26TAADFM_OTA_Boot/DefaultBuild/RX26TAADFM_OTA_Boot.mot) | 491 条 S-record 校验有效，7,691 字节地址载荷，包括 0xFFFC0000–0xFFFC1D5E、Option setting 44 B、顶部向量 128 B；复位 0xFFFC0000 |
| Boot DefaultBuild [裁剪 _boot.mot](RX26TAADFM_OTA_Boot/DefaultBuild/RX26TAADFM_OTA_Boot_boot.mot) | 11 条记录校验有效，数据仅 0xFFFFFF80–0xFFFFFFFF 共 128 B，不含 0xFFFFE000 代码；复位仍指 0xFFFC0000 |
| Boot [Hex 模式 HEX](RX26TAADFM_OTA_Boot/Hex/RX26TAADFM_OTA_Boot.hex) | 5 条 Intel HEX 校验有效，仅顶部 128 B，入口 0xFFFC0000 |
| App DefaultBuild MOT / [Bin 下同名 MOT](RX26TAADFM_OTA_App/Bin/RX26TAADFM_OTA_App.mot) | 两者完全相同；491 条 S-record 校验有效，7,697 地址字节（程序 0xFFFE8000–0xFFFE9D64、Option setting 44 B、向量 128 B），复位 0xFFFE8000 |
| App DefaultBuild [HEX](RX26TAADFM_OTA_App/DefaultBuild/RX26TAADFM_OTA_App.hex) | 48 条 HEX 校验有效，7,697 字节地址范围与旧 MOT 一致 |

旧 App MOT 与当前 App BIN 地址交集 7,525 字节，1,585 相同、5,940 不同。[App DefaultBuild MAP](RX26TAADFM_OTA_App/DefaultBuild/RX26TAADFM_OTA_App.map) 的 main 只有 1 B，P 末端 0xFFFE9D64，而 Bin MAP 的 main 0xF B 并有 TMR 驱动，不是同一构建。[Boot DefaultBuild MAP](RX26TAADFM_OTA_Boot/DefaultBuild/RX26TAADFM_OTA_Boot.map) 的程序也从 0xFFFC0000 开始，裁剪向量不会让代码重定位到 0xFFFFE000。

### 自己做一次离线核对

在仓库根目录运行 Python 3（只读取文件）：

    from pathlib import Path
    def read(p): return Path(p).read_bytes()
    app = read("RX26TAADFM_OTA_App/Bin/RX26TAADFM_OTA_App.bin")
    boot = read("RX26TAADFM_OTA_Boot/Bin/RX26TAADFM_OTA_Boot.bin")
    root = read("merged_boot_app.bin")
    other = read("RX26TAADFM_OTA_App/Bin/merged_boot_app.bin")
    assert len(app) == 0x16000 and len(boot) == 0x2000
    assert len(root) == len(other) == 0x18000
    assert root == app + boot
    for label, raw in [("root", root), ("nested", other)]:
        entry = int.from_bytes(raw[-4:], "little")
        print(label, len(raw), f"reset=0x{entry:08X}",
              "entry covered:", 0xFFFE8000 <= entry <= 0xFFFFFFFF)
    print("mismatching offsets:", sum(a != b for a,b in zip(root,other)))

当前提交预期：

    root 98304 reset=0xFFFFE000 entry covered: True
    nested 98304 reset=0xFFFC0000 entry covered: False
    mismatching offsets: 12847

covered 仅判断复位指针是否落在文件范围，不判断入口指令有效、安全认证或实板启动。

## 7. 如何重新做这次合并，而不是拿错模式？

1. 打开两个 .mtpj，核对实际器件、工具版本、硬件配置，先备份已有产物。
2. 各自选择 **Bin** 模式，重做时查看 MAP 中 PResetPRG、固定向量、导出范围和 FF 填充，而非只看 Build ended。
3. [批处理](Srec_bin_RX26TAA_OTA.bat) 写死了本机路径，在自己的副本核对 SRecord 安装与路径，再用新文件名输出。核心命令（仓库根目录）：

    srec_cat "RX26TAADFM_OTA_App/Bin/RX26TAADFM_OTA_App.bin" -Binary -offset 0x0 "RX26TAADFM_OTA_Boot/Bin/RX26TAADFM_OTA_Boot.bin" -Binary -offset 0x16000 -o merged_check.bin -Binary

4. 对新镜像做长度、拼接、MAP 落点和复位字复核。历史 [merge_boot_main.txt](RX26TAADFM_OTA_App/merge_boot_main.txt) 输出名为 merged_boot_main.bin；不要与仓库两份 merged_boot_app.bin 混淆。
5. 另有 [Boot sub_bin.txt](RX26TAADFM_OTA_Boot/sub_bin.txt)、[App sub_bin.txt](RX26TAADFM_OTA_App/sub_bin.txt) 记录 ABS 转 STYP/IHEX/Binary 或合并 ABS 的尝试；后者覆盖 0xFFFC0000–0xFFFFFFFF 全 256 KiB，不是当前 96 KiB 的导出规则。

BSP 独立 Option setting 地址在 0x00120040/48/50/A0 等处，旧 MOT/HEX 有这些字节，但高地址裁剪 BIN 没有。生产编程若需要配置启动模式和保护选项，必须按设备手册、授权编程流程及回读确认，不应将历史默认值写到实际板子。

## 8. 下一步怎样才算 OTA 闭环？

| 项目 | 现在 | 后续 |
|---|---|---|
| 链接、组合 | 已有 MAP/BIN、直接逐字节检查 | 同一明确配置重构，全部产物独立核对 |
| Boot 首次入口 | 根镜像复位指针在 Boot 范围 | 如需实板试验，使用独立可恢复板，复位真实 PC、Flash 回读和启动路径 |
| App 运行 | 当前 TMR 源码和 Bin MAP | 明确 Boot→App 交接及异常/中断归属，实际 App 入口、变量和 IRQ 观察 |
| OTA 协议与 Flash 更新 | 未实现 | 设计传输、地址验证、完整性校验、擦写、错误处理、可靠签名/版本及失败策略 |
| 掉电恢复/双 Bank | 当前 BSP Linear，无实板记录 | 先确认实际 Flash 映射，再设计并验证断电恢复和回滚 |

本文仅增加双语说明与原创 SVG，保留已有代码、配置、历史记录和固件。Renesas 生成源码的版权与 BSD-3-Clause 标记保留，图为依据链接 MAP、源码和文件字节重绘，不是板级原理图或测量结果。
