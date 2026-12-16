# TRIO QUEST V5.1 — 纯 Verilog FPGA 三人同屏协作闯关游戏机

> **Digilent Nexys A7-100T (`xc7a100tcsg324-1`) · 纯 Verilog-2005 硬件实现 · 无软核 CPU · `0 BRAM` · `0 DSP` · `0 Latch`**

**TRIO QUEST V5.1 (TRIO COOP)** 是一款完全由数字逻辑电路实现的 3 人同屏实时协作横版平台闯关游戏机。项目采用 **Racing-the-Beam（追光束）平衡两级流水线** 直接输出 `640×480 @ 60 Hz` 12-bit 像素艺术画面，无需任何帧缓冲 SRAM/BRAM；同时内置 **4 通道 NES 2A03 风格硬件音频合成器（2 阶 ΔΣ DAC）** 与 **100M/10M 自适应以太网 RMII UDP 实时图传**，既可以接 VGA 显示器脱机畅玩，也能一根网线直连电脑预览并转发键鼠/手柄操作。

![标题画面](docs/images/title.png)

---

## 游戏画面预览

| L1 月夜遗迹（三色专属星星） | L4 翡翠天空城（极光 / 反重力 / 风区） |
| :---: | :---: |
| ![L1 月夜遗迹](docs/images/level1_moon_ruins.png) | ![L4 翡翠天空城](docs/images/level4_jade_sky.png) |

| L5 Boss 战：双板破盾 → `PARRY!` 紫金核心弹 | L5 Boss 战：P3 金盾弹反 → 金白彗星反击 |
| :---: | :---: |
| ![L5 Boss 破盾](docs/images/level5_boss_parryable.png) | ![L5 Boss 弹反](docs/images/level5_boss_reflected.png) |

> 更多关卡截图（L2 沙地神殿、L3 暗影手电筒迷宫、L5 护罩形态）见 [`docs/images/`](docs/images/)。

---

## 核心玩法与特色

### 1. 三角色互补分工（每人仅需「左 / 右 / 跳」三键）

| 角色 | 颜色 | 默认按键 | 专属能力 | 专属收集物 |
| :--- | :---: | :--- | :--- | :--- |
| **P1** | 红 | `A / D / W` | 高速移动 + **二段跳** + L4 **重力翻转**（倒挂天花板开路） | 红星（高空 / 天花板） |
| **P2** | 青 | `J / L / I`（或 `← / → / ↑`） | 空中**滑翔** + **EMP 护场**（免疫并屏蔽致命蓝色激光） | 青星（蓝色激光柱内） |
| **P3** | 黄 | `F / H / T` 或 Pmod `JA` 手柄 / Xbox 手柄 | **击碎裂纹木墙** + **重压板** + **金色护盾弹反火球** | 金星（裂纹木墙 / 高危炮火区） |

- **动作手感打磨**：内建土狼时间（5 帧）、跳跃预输入（5 帧）、头顶擦边自动侧移（3 px Corner Correction）、打击顿帧与震屏反馈。
- **五套主题关卡 + 三阶段 Boss 战**：
  1. **L1 月夜遗迹**：教学关，融合激光、弹簧、踏板、木墙与三色专属星星；
  2. **L2 沙地神殿**：双人协同推箱、悬空蓝激光与机关门；
  3. **L3 暗影迷宫**：黑房动态手电筒视野、三色门、脉冲炮塔与限时能量桥；
  4. **L4 翡翠天空城**：极光背景、上升气流风区、双向传送门与重力翻转；
  5. **L5 熔岩核心 Boss 战**：日食与涨潮岩浆场景；需 **P1 踩红板 + P2 顶着蓝激光踩青板** 共同击碎 Boss 的红青八角能量护罩（3 秒破防窗口），随后 **P3 用金盾迎面弹反紫金核心弹**，化作追踪金白炽焰弹命中 Boss 扣血（3 阶段逐步加速）。

### 2. 硬核数字系统技术亮点

- **零帧缓冲追光束渲染引擎（`rtl/game_draw.v`）**：平衡两级流水线，0 BRAM / 0 DSP，利用零乘法器八角几何绘制 Boss 护罩、盾反火花、手电筒光圈与 Bayer 抖动渐变背景。
- **4 通道硬件芯片音乐合成器（`rtl/pwm_audio.v`）**：2 阶 Candy CIFB ΔΣ 调制器 + 1-LSB TPDF 抖动，50.00% 精确静音中点消除开关爆音；支持 16 路优先级 SFX、双主题动态加速 BGM 与自动 Ducking 闪避。
- **单主时钟域 + 严谨跨时钟域设计**：游戏逻辑、VGA、音频和按键解码统一在 `25.2 MHz` 像素时钟域并按场消隐首行 `frame_tick` 单拍推进，彻底消除撕裂；RMII `50 MHz` 异步图传采用 480B 行邮箱 + 2-FF 握手同步，所有 VGA 与 RMII 输出引脚强制打入 `IOB (OLOGIC)`。
- **多通道输入与显示**：
  - 显示：板载 12-bit VGA 直出 + 100M/10M 自适应以太网 UDP 实时图传（`320×240 RGB444`）；
  - 输入：板载 USB-HOST（PS/2 协议键盘）、Pmod `JA` 实体三键手柄、JXADC `AD11` 电阻梯手柄、以及 PC 端 USB-UART 键盘/Xbox 手柄转发。

---

## 实测硬件资源与时序指标（Vivado 2025.2）

目标器件：**Artix-7 `xc7a100tcsg324-1`**（Digilent Nexys A7-100T）

| 指标 | 纯 VGA 版 (`game_top`) | 网口图传 + VGA 全功能版 (`ethernet_preview`) |
| :--- | :---: | :---: |
| **Slice LUTs** | `23,248 / 63,400 (36.67%)` | `24,540 / 63,400 (38.71%)` |
| **Flip-Flops** | `1,636 / 126,800 (1.29%)` | `2,083 / 126,800 (1.64%)` |
| **BRAM / DSP / Latch** | **`0 / 0 / 0`** | **`0 / 0 / 0`** |
| **WNS（建立时间裕量）** | **`+2.016 ns`** | **`+0.641 ns`** |
| **WHS（保持时间裕量）** | **`+0.076 ns`** | **`+0.071 ns`** |
| **DRC 检查** | **`0 Error / 0 Warning`** | **`0 Error / 0 Warning`** |
| **IOB (`OLOGIC`) 打包** | `14 / 14`（全部 VGA 引脚） | `17 / 17`（全部 VGA + RMII TX 引脚） |
| **XSim 自动化仿真** | 15/15 Testbenches **PASS** | 含 65 ms 整机全帧扫描 & UDP 对齐验证 |

---

## 快速上手

### 方式 A：直接下载预编译 `.bit` 烧录（免综合）

1. 前往本仓库右侧 **Releases** 页面下载 `v5.1` 对应的位流文件：
   - `game_top.bit`：纯 VGA + 板载 USB 键盘 + Pmod `JA` 三键手柄（推荐日常游玩）；
   - `ethernet_preview.bit`：VGA + 网口 UDP 实时图传 + 电脑键鼠/Xbox 手柄转发（无 VGA 显示器时强烈推荐）；
   - `vga_adkeyboard.bit`：VGA + JXADC `AD11` 电阻梯手柄版本。
2. 用 USB 线连接 Nexys A7-100T 的 `PROG` 口，在 Vivado Hardware Manager 中下载对应 `.bit` 即可运行（也可写入 FAT32 microSD 卡实现断电自启动，详见 [`docs/HARDWARE_AND_JLC.md`](docs/HARDWARE_AND_JLC.md)）。

### 方式 B：从源码运行仿真与综合

> **Windows 提示**：Vivado XSim 要求工程路径为纯英文，建议将仓库克隆到如 `D:\TrioQuest-FPGA` 的英文目录；若路径含中文，`scripts/run_vivado.ps1` 会自动拷贝到纯英文临时目录运行。

```powershell
# 1. 运行 14 个核心模块与整机快检仿真（约 30 秒）
.\scripts\run_vivado.ps1 -Mode Sim

# 2. 运行全部 15 个仿真（含 65 ms 完整多帧扫描 tb_game_top_full，约 3 分钟）
.\scripts\run_vivado.ps1 -Mode Sim -Full

# 3. 批处理综合并生成位流（可选 game_top / ethernet_preview / vga_adkeyboard / kbd_test_top）
.\scripts\run_vivado.ps1 -Mode Build -Variant game_top
.\scripts\run_vivado.ps1 -Mode Build -Variant ethernet_preview

# 4. 打开 Vivado GUI 工程查看源码与波形
.\scripts\run_vivado.ps1 -Mode Project
```

也可以在仓库根目录直接调用 Vivado Tcl 命令：

```powershell
vivado -mode batch -source vivado/build_game.tcl
vivado -mode batch -source vivado/build_game.tcl -tclargs ethernet_preview
```

### 方式 C：无 VGA 显示器？用一根网线在电脑上玩

1. 给开发板烧录 `ethernet_preview.bit`，用网线直连开发板 RJ45 网口与电脑有线网口（保持 USB 线连接用于供电与 UART 按键转发）。
2. （可选）安装加速库让渲染更流畅（不装也可使用 Python 内置 `tkinter` 直接运行）：
   ```powershell
   pip install -r tools/requirements.txt
   ```
3. 启动电脑端实时监视与控制程序：
   ```powershell
   python tools/ethernet_preview.py
   ```
   - 如需手动指定串口：`python tools/ethernet_preview.py --serial COM12`
   - 点击窗口后即可直接用电脑键盘控制三人（`A/D/W`、`J/L/I` 或方向键、`F/H/T`），或直接插入 Windows Xbox 手柄控制 P3！

---

## 板载开关与外设速查

| 接口 / 开关 | 功能说明 |
| :--- | :--- |
| `SW[2:0]` | 关卡直选：`000` 标题页，`001`~`101` 直达 L1~L5 |
| `SW[3]` / 键盘 `M` | 静音 / 恢复背景音乐 BGM（顶栏 `M:BGM` 带删除线提示） |
| `SW[4]` | 音量减半（适合宿舍/教室演示） |
| 键盘 `P` | 暂停 / 继续游戏 |
| 键盘 `R` / `ESC` | 重开当前关卡并清除残留按键状态 |
| `USB HOST` | 接标准 USB-HID 键盘（通过板载 PIC24 转 PS/2） |
| `VGA` + `3.5mm AUDIO` | 640×480 @ 60Hz 视频输出 + ΔΣ 模拟音频输出 |
| `Pmod JA` (`JA1~JA3`, `JA5=GND`) | 外接 P3 实体三键手柄（左/右/跳，低电平有效，内部上拉） |
| `7-Segment` | 实时显示通关计时与死亡计数（`MM.SS  d.XX`） |
| `LED[15:0]` | 心跳、Boss 护罩/弹反态、三色星拾取状态（`LED[7:5]`）与按键诊断 |

---

## 仓库目录结构

```text
TrioQuest-FPGA/
├── rtl/                   # 全部纯 Verilog-2005 硬件模块（19 个文件）
├── sim/                   # 15 个主 Testbench + checks/ 下的 5 个专项验证用例
├── vivado/                # Nexys A7-100T 引脚约束 (.xdc) 与批处理构建脚本 (.tcl)
├── scripts/               # 便携 PowerShell 自动化脚本 (仿真 / 构建 / 打开工程)
├── tools/                 # PC 端 UDP 实时图传与键鼠/手柄转发上位机 (Python)
└── docs/
    ├── ARCHITECTURE.md    # 系统架构、流水线、音频合成器与 CDC 详细说明
    ├── HARDWARE_AND_JLC.md# 硬件接线、脱机启动与嘉立创 P3 手柄扩展板设计方案
    └── images/            # 640×480 实测像素截图
```

---

## 扩展文档

- 系统硬件架构与仿真验证说明：[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)
- 硬件接线、microSD 脱机启动与 **嘉立创 P3 Pmod 手柄扩展板设计（原理图与 BOM）**：[docs/HARDWARE_AND_JLC.md](docs/HARDWARE_AND_JLC.md)

---

## 开源协议

本项目采用 [MIT License](LICENSE) 开源，欢迎学习、二次开发与移植到其他 FPGA 平台（如 Basys 3 / Arty A7 / Tang Primer 等）。如果觉得有意思，欢迎点一个 Star！
