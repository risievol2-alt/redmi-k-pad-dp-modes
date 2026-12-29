# K Pad DP 档位解锁

把外接 HDMI/DP 的首选时序换成 1080p120 / 1440p60 / 4K30，靠运行期 EDID 覆盖实现，不改系统分区。

## v1.6.3 特性：显示实际输出 + 高亮当前档位 + 修复内屏设置命名空间

- **顶部卡片与列表实时显示真实物理输出**：从 `dumpsys display` 读取 `TYPE_EXTERNAL` 的当前分辨率与刷新率，即使在 `native`（原厂未覆盖）下也明确显示 **`实际输出：3840×2160 @60 · 原厂默认（未覆盖）`**，并给列表里正在运行的档位标上 **`当前输出`** 徽章。
- **修复 HyperOS 4 内屏高刷设置命名空间**：`refresh_sync.sh` 改为读写 **`secure/miui_refresh_rate`**、**`secure/user_refresh_rate`** 及 `system/is_smart_fps`（修复此前误读写 `system` 导致读到 `null` 的问题）。
- **`status.sh` 补齐状态字段**：增加 `实际输出`、`带宽模式` 与 `内屏对齐`。

## 原理

- 内核 debugfs 暴露 `/sys/kernel/debug/dri/0/DP-1/edid_override`
- 外接屏的 `supportedModes` 只有一项：MTK HWC 只发布 EDID 的 **首选时序**（第一条 DTD）
- 因此改第一条 DTD = 改系统里那唯一一档输出

已验证：写入 4K30 DTD 后拔插，`dmesg` 出现 `MSA:Htt=4400 Vtt=2250 Hact=3840 Vact=2160, fps=30`，
`dumpsys display` 变成 `3840 x 2160, renderFrameRate 30`。

## 使用

1. 接入任意显示器/采集卡，在管理器里点「动作」按钮轮换档位，或在 WebUI 里点选
2. **切完拔插一次 HDMI 线**（DP 只在热插拔时重读 EDID）
3. `native` = 清除覆盖，回到当前设备的原厂 EDID

## 档位与硬件上限

| 档位 | 像素时钟 | 说明 |
|---|---|---|
| 3840×2160@30 | 297 MHz | 分辨率上限 |
| 2560×1440@60 | 241.7 MHz | 取决于显示设备是否支持 1440p |
| 1920×1080@120 | 297 MHz | 帧率上限，取决于显示设备是否声明 VIC 63 |
| 1920×1080@60 | 148.5 MHz | 标准 |
| native | — | 清除覆盖，原厂 EDID |

4K60 / 1440p120 / 1080p144 不存在：2 lane HBR2 + 无 DSC + 297 MHz 像素时钟三重限制。

## 换显示设备后

- 正常情况下**无需手动操作**：直接切档位会自动读取并缓存新设备的真实 EDID。
- 若你之前处于覆盖状态且内核未在软件重测时刷新 DDC，脚本会提示你先切 `native` 拔插一次 HDMI 线（或点 WebUI 里的「重新读取当前设备 EDID」）。

## 卸载与回滚

- 卸载模块会清除 `edid_override`，重启即完全恢复原生。
