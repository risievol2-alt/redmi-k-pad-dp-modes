#!/system/bin/sh
# 强制重新读取当前连接显示设备的真实 EDID 并缓存
MODDIR=${MODDIR:-$(cd "$(dirname "$0")/.." 2>/dev/null && pwd)}
. "$MODDIR/bin/common.sh"

capture_real_edid 1
rc=$?
case "$rc" in
  0)
    echo "OK: 已自动读取并缓存设备 $CAPTURED_FP（${CAPTURED_SIZE} 字节, md5 $CAPTURED_MD5）"
    exit 0
    ;;
  10)
    echo "WARN: 已清除覆盖，但内核尚未重读 DDC。请拔插一次 HDMI 线后再点「重新读取」"
    exit 10
    ;;
  *)
    echo "ERR: 读不到有效 EDID（请确认外接显示器/采集卡已连接）"
    exit 1
    ;;
esac
