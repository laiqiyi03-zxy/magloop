# MagLoop — 磁滞回线数据处理库

MagLoop 是一个用 MoonBit 编写的磁滞回线（M-H loop）数据处理库：解析 VSM / 磁强计导出的两列文本数据，分离上升支与下降支，提取剩磁 Mr、矫顽力 Hc、饱和磁化强度估计 Ms、矩形比 Mr/Ms 与回线面积，并输出 JSON / CSV 报告。纯函数、零第三方依赖，可在 MoonBit 的所有后端运行。

> English summary: MagLoop is a dependency-free MoonBit library for magnetic hysteresis-loop analysis. It parses two-column VSM/magnetometer text exports, splits ascending/descending branches, extracts remanence, coercivity, a high-field saturation estimate, squareness and loop area, and renders JSON/CSV reports. Unit helpers cover Oe ↔ A/m and emu/cm³ ↔ A/m.

## 快速开始

```bash
moon test          # 运行测试（合成回线真值验证）
moon run cmd/main  # 一键演示：合成回线 → 解析 → 指标报告
```

演示输出（真值 Ms = 800 emu/cm³、Hc = 120 Oe）：

```
Mr (remanence)        = 771.22 emu/cm3
Hc (coercivity)       = 120 Oe
Ms (estimate)         = 800 emu/cm3
Squareness Mr/Ms      = 0.964
Loop area             = 384000 Oe*emu/cm3
```

## API

| 函数 | 说明 |
|---|---|
| `parse(text)` | 解析两列 (H, M) 文本，容忍表头、逗号/空格/制表符/分号分隔与科学计数法；无两个数值 token 的行跳过，多余列忽略 |
| `parse_number(token)` | 单个十进制数解析（含科学计数法），失败返回 `None` |
| `branches(points)` | 按行进方向分离上升支/下降支，各自按 H 升序排序 |
| `metrics(points)` | 提取 Mr、Hc、Ms 估计、矩形比、回线面积、H/M 极值与点数 |
| `smooth(points, window)` | 对 M 做居中滑动平均（window 自动取奇数） |
| `oe_to_am` / `am_to_oe` | Oe ↔ A/m（1 Oe = 1000/(4π) A/m） |
| `emu_cm3_to_am` / `am_to_emu_cm3` | emu/cm³ ↔ A/m（1 emu/cm³ = 1000 A/m） |
| `oe_to_tesla_vacuum` / `gauss_to_tesla` | 真空磁感应强度换算（1 Oe ↔ 10⁻⁴ T；材料内部 B 还含 μ₀M 项） |
| `report_json(mt, h_unit, m_unit)` | JSON 报告字符串 |
| `report_csv(mt, h_unit, m_unit)` | CSV 报告字符串（表头 + 一行） |

单位约定：库不强制单位，H 与 M 用调用方一致的单位即可（如 Oe 与 emu/cm³，或 A/m 与 A/m）；回线面积单位为 [H]·[M]，SI 单位下乘以 μ₀ 即为每周期磁滞损耗能量密度（J/m³）。

## 方法与局限性

- **Mr / Hc**：在每条支上做线性插值（H=0 处取 M、M=0 处取 H），两支取绝对值平均。插值精度受采样步长限制，步长越小越准；数据噪声大时建议先 `smooth`。
- **Ms 为估计值，不是直接测量**：用 |H| ≥ 0.8·H_max 的高场段做最小二乘拟合 `M = sign(H)·Ms + χ·H`，假设该区间趋近饱和主要由线性高场磁化率 χ 描述。若样品远未饱和、或存在明显的 1/H 趋近饱和项，该估计会系统性偏离，报告中字段名为 `ms_estimate` 以示区别。
- **回线面积**：对原始测量序列做梯形积分 |∮ M dH| 并闭合回路；序列必须按实际测量顺序给出，乱序数据会得到错误面积。
- **分支分离**按相邻点 H 的增减方向判定；含多次往返（小回线 minor loop）的数据会被合并到两条主支中，暂不支持小回线分析。
- 解析器只取每行前两个数值列；若导出文件列序为 (M, H) 或含时间列在前，需调用方预处理。

## 测试

`moon test` 共 8 个测试，核心是用 tanh 模型生成已知真值的合成回线（下降支 M = Ms·tanh((H+Hc)/w)，上升支 M = Ms·tanh((H−Hc)/w)，真值 Mr = Ms·tanh(Hc/w)），断言提取的 Mr/Hc/Ms 在容差内；另含解析容错、分支排序、单位换算往返、平滑与报告格式测试。

## 许可证

Apache-2.0
