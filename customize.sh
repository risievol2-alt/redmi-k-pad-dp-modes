#!/system/bin/sh
SKIPUNZIP=0
MODDIR=${MODPATH}
DATA=/data/adb/kpad_dp_modes

ui_print "- K Pad DP 档位解锁 v1.6.0（CVT-RB v2 + DisplayID + K Pad 栏）"
mkdir -p "$DATA" "$DATA/bases" "$DATA/log"

[ -s "$DATA/current_profile" ] || echo native > "$DATA/current_profile"

set_perm_recursive "$MODDIR" 0 0 0755 0644
set_perm "$MODDIR/bin/common.sh"       0 0 0755
set_perm "$MODDIR/bin/apply.sh"        0 0 0755
set_perm "$MODDIR/bin/base.sh"         0 0 0755
set_perm "$MODDIR/bin/capture.sh"      0 0 0755
set_perm "$MODDIR/bin/edid_info.sh"    0 0 0755
set_perm "$MODDIR/bin/refresh_sync.sh" 0 0 0755
set_perm "$MODDIR/bin/status.sh"       0 0 0755
set_perm "$MODDIR/action.sh"        0 0 0755
set_perm "$MODDIR/service.sh"       0 0 0755
set_perm "$MODDIR/uninstall.sh"     0 0 0755
ui_print "- 安装完成：换显示器/采集卡会自动读取并缓存真实 EDID"
ui_print "- 提示：管理器里点「动作」可轮换档位，或在 WebUI 中选择"
