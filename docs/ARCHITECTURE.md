# TRIO QUEST V5.1 系统架构与验证说明

本文档面向希望深入阅读 RTL 代码或二次开发/移植到其他 FPGA 平台的开发者，梳理整机的数据流、关键模块设计与仿真闭环。

---

## 1. 顶层数据流与时钟域划分

```text
100 MHz 板载晶振
   └─► pixel_clock_reset.v (MMCME2_ADV) ──► 25.2 MHz 主像素时钟域（游戏逻辑 / VGA / 音频 / 输入 / 数码管）
                                              └─► vga_timing.v 生成 (x, y, visible, frame_tick)

   └─► game_eth_clock.v (可选 RMII)      ──► 50.0 MHz RMII 参考时钟域
                                              └─► vga_udp_tx.v（480B 行邮箱 + 2-FF req/ack 握手跨时钟域）
```

### 核心设计原则
1. **单主时钟域防撕裂**：游戏物理、关卡规则、音频合成、按键采样与 VGA 扫描完全同步在 **25.2 MHz**；状态更新严格限定在每帧场消隐第一行的单拍脉冲 `frame_tick` (`x == 0 && y == 480`)，杜绝画面半帧更新与撕裂。
2. **一拍显示屏障**：`game_core.v → game_draw.v` 之间对运动平台、碎裂砖、步进机关做 1 拍寄存隔离，确保组合关键路径可控（纯 VGA 版 `WNS = +2.016 ns`）。
3. **IOB (`OLOGIC`) 全打包**：`game.xdc` 与 `ethernet_preview.xdc` 强制将 `VGA_R/G/B`、`VGA_HS/VS` 与 `ETH_TXD/TXEN` 寄存器打入引脚旁 `OLOGIC`，消除布线偏斜。

---

## 2. RTL 模块清单（`rtl/`）

| 模块文件 | 核心职责 |
| :--- | :--- |
| `game_top.v` | 顶层封装，根据宏 `GAME_ETH_PREVIEW` / `GAME_ADKEYBOARD` 条件例化网口图传、UART 键盘、AD11 电阻手柄与 ILA |
| `pixel_clock_reset.v` | 基于 `MMCME2_ADV` 将 100 MHz 转为 25.2 MHz，并在锁相环锁定后同步两拍释放复位 |
| `ps2_rx.v` | PS/2 接收器，内建 **8-bit 滞回滤波（~317 ns 抗振铃）**、奇校验检查与位间超时自动恢复 |
| `player_input.v` | 合并 PS/2 键盘、Pmod `JA` 三键手柄、可选 AD11 电阻手柄与可选 PC UART 键码；含消抖与跳键边沿锁存 |
| `adkeyboard.v` | 利用 Artix-7 内部 XADC (`AD11`) 采样电阻梯分压，支持 `SW15/BTNC` 现场一键标定 |
| `pc_keyboard_uart.v` | `115200 8N1` UART 接收器，解码 `ethernet_preview.py` 转发的 12-bit 按键状态（带 120 ms 超时自动松键保护） |
| `game_core.v` | 像素域总控互连：衔接输入、规则、关卡地图、物理运动、渲染与音频 |
| `level_map.v` | 5 关瓦片地图、平台、机关槽位与三色专属星星坐标定义（纯组合 ROM，0 BRAM） |
| `game_hazard_track.v` | 移动悬浮平台与巡逻电锯的通用往返轨迹步进模块 |
| `player_move.v` | 三角色物理引擎：半重力、单向平台、叠罗汉、土狼时间（5 帧）、跳跃预输入（5 帧）、头顶 3 px 擦边纠偏与角色专属技能 |
| `game_rules.v` | 关卡状态机、踏板/能量桥/传送门/推箱/炮塔/护盾逻辑、L5 双板破盾 + 紫金核心弹弹反 Boss 战与 48 帧量子吸入过关演出 |
| `game_draw.v` + `game_draw_assets.vh` | **平衡两级流水追光束渲染器**：A 级按下一像素 `(nx, ny)` 并行预取地形、16 类机关、精灵、Boss 护罩与手电筒光圈；B 级并行合成背景/HUD/覆盖层，0 BRAM / 0 DSP |
| `vga_timing.v` | 标准 `640×480 @ 60 Hz` VGA 扫描计数与消隐脉冲发生器 |
| `pwm_audio.v` | 4 通道 NES 2A03 风格硬件合成器（方波 + 三角波 + 噪声 + SFX）+ 2 阶 Candy CIFB ΔΣ DAC，50% 静音中点防爆音 |
| `seven_seg.v` | 8 位数码管动态扫描（`MM.SS  d.XX`），切位消隐 64 拍（~2.5 µs）匹配 Nexys A7 PNP 阳极三极管关断时间，彻底消除重影 |
| `game_eth_clock.v` / `game_phy_status.v` / `vga_udp_tx.v` | 以太网 RMII 50 MHz 时钟、PHY 链路状态读取与 UDP 36768 像素行打包发送（100M 逐帧 / 10M 8-pass 交错自适应） |
| `kbd_test_top.v` | 独立键盘排查顶层，将 A/D/W/J/L/I 实时映射到 `LED[5:0]` 用于排查 USB-HID 键盘兼容性 |

---

## 3. 自动化仿真验证矩阵（`sim/`）

使用 `.\scripts\run_vivado.ps1 -Mode Sim -Full` 可一键回归全部 15 个 Vivado XSim 仿真用例：

| Testbench | 验证范围 |
| :--- | :--- |
| `tb_pixel_clock_reset.v` | UNISIM `MMCME2_ADV` 25.2 MHz（周期 39.683 ns）锁定、两拍同步复位释放与重复位 |
| `tb_ps2_rx.v` | 短毛刺滤波、奇校验错误、停止位异常、字节间超时与自动恢复 |
| `tb_input.v` | 72 项断言：普通/扩展扫描码、断码、连发过滤、跨帧跳跃锁存与 `JA` 手柄消抖 |
| `tb_player_move.v` | 129 项断言：碰撞检测、单向平台、二段跳/滑翔/重力翻转、叠罗汉与重生 |
| `tb_level_map.v` | 5 关几何数据、动态桥面与碎裂砖块更新 |
| `tb_game_hazard_track.v` | 往返运动端点限幅与反向 |
| `tb_game_rules.v` | 开局、暂停、过关、三色星星角色互斥、L5 双板破盾与 P3 弹反扣血 |
| `tb_game_core.v` | 端到端信号链：PS/2 键码 → 角色移动 → `frame_tick` 边界提交 → 暂停 → RGB 输出 |
| `tb_game_draw.v` | 26 项像素断言：标题页、三角色、三色星、HUD、消隐黑边、Boss 与结算画面 |
| `tb_vga_timing.v` | 完整 420,000 拍（307,200 有效像素），每帧严格 1 拍 `frame_tick` |
| `tb_seven_seg.v` | 8 位轮扫、小数点与 64 拍消隐防重影 |
| `tb_pwm_audio.v` | 静音 50% 占空比中点、16 路音效优先级、持续时间与 `SW[4]` 半音量 |
| `tb_adkeyboard.v` | XADC 采样注入、标定、重复值拒绝与方向映射 |
| `tb_game_top.v` | 整机快捷回归（真实 UNISIM 时钟 + PS/2 + JA + VGA） |
| `tb_game_top_full.v` | 65.24 ms 无跳帧整机连续扫描，跨越 4 次自然 `frame_tick` |

`sim/checks/` 目录还包含 5 个专项验证脚本（震屏函数 32,768 组合穷举等价验证、RMII 时钟与 PHY、UDP 像素行对齐、键盘诊断顶层）。
