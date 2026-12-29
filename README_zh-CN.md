# K Pad DP 档位解锁

把外接 HDMI/DP 的首选时序换成 1080p120 / 1440p60 / 4K30，靠运行期 EDID 覆盖实现，不改系统分区。

## v1.6.0 特性：CVT-RB v2 + DisplayID + 内屏高刷对齐 + K Pad 栏

1. **默认内置 `CVT-RB v2` 窄消隐（`HBlank=80`）**：不再做成开关，所有合成时序（CEA VIC / 标准时序 / DisplayID / K Pad 本体档位）直接节省约 3% 带宽（如 `2560×1440@90` 与 `1920×1080@144` 均可压进 `360 MHz`）。
2. **新增 `DisplayID` 扩展块解析（`tag 0x70`）**：支持 Type I（`0x03`）与 Type VII（`0x22`）时序描述符，高刷电竞屏写在 DisplayID 里的 `1080p144` / `2K144` / `2K165` / `4K120` 也可自动识别。
3. **可选「内屏高刷对齐（无注入）」开关**（[refresh_sync.sh](bin/refresh_sync.sh)）：默认关闭，开启后无需 Frida，仅通过 HyperOS 刷新率设置（`144Hz` 设 `miui_refresh_rate=180`、`120Hz` 设 `120`）减少跨频掉帧；关闭/恢复 `native`/卸载时自动还原备份。
4. **新增第 4 栏 `K Pad`**：在 `自动检测 | 2-lane | 4-lane` 后加入 `K Pad` 栏，忽略外接设备 EDID 过滤，直接展示 K Pad 本体可输出的全部档位（基于 `CVT-RB v2` 窄消隐，共 23 档）。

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
