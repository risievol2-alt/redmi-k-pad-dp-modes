#!/system/bin/sh
MODDIR=${MODDIR:-$(cd "$(dirname "$0")/.." 2>/dev/null && pwd)}
. "$MODDIR/bin/common.sh"

CUR=$(cat "$DATA/current_profile" 2>/dev/null)
[ -n "$CUR" ] || CUR=native
OV_BYTES=$(override_size)
OV_STATE="未覆盖（原厂）"
if [ -f "$DATA/override_active" ] || [ "${OV_BYTES:-0}" -gt 0 ]; then
  OV_STATE="覆盖中（${OV_BYTES:-0} 字节）"
fi
SINK=$(cat "$DATA/current_sink" 2>/dev/null)
[ -n "$SINK" ] || SINK="（未记录）"
LANE=$(cat "$DATA/lane_mode" 2>/dev/null)
[ -n "$LANE" ] || LANE=2lane
SYNC=$(cat "$DATA/sync_refresh" 2>/dev/null)
[ "$SYNC" = "on" ] || SYNC=off
ACTIVE_MODE=""
if [ "$(cat "$DRM/status" 2>/dev/null)" = "connected" ]; then
  ACTIVE_MODE=$(dumpsys display 2>/dev/null | awk '
    /DisplayDeviceInfo\{/ && /type EXTERNAL/ {
      if (match($0, /[0-9]+ x [0-9]+/)) {
        res = substr($0, RSTART, RLENGTH)
        gsub(/ x /, "x", res)
        if (match($0, /renderFrameRate [0-9.]+/)) {
          fps = substr($0, RSTART+16, RLENGTH-16)
          printf "%s@%d", res, int(fps + 0.5)
          exit
        }
      }
    }')
fi

echo "档位配置: $CUR"
echo "实际输出: ${ACTIVE_MODE:-（未连接或未知）}"
echo "覆盖状态: $OV_STATE"
echo "带宽模式: $LANE"
echo "内屏对齐: $SYNC"
echo "当前缓存设备: $SINK"
echo "DP 状态: $(cat "$DRM/status" 2>/dev/null)"
echo "首选模式: $(head -1 "$DRM/modes" 2>/dev/null)"
echo "模式总数: $(wc -l < "$DRM/modes" 2>/dev/null)"
if [ -f "$DATA/last_override_md5" ]; then
  echo "覆盖 md5: $(cat "$DATA/last_override_md5" 2>/dev/null)"
else
  echo "覆盖 md5: （无）"
fi
