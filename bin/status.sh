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

echo "档位: $CUR"
echo "覆盖状态: $OV_STATE"
echo "当前缓存设备: $SINK"
echo "DP 状态: $(cat "$DRM/status" 2>/dev/null)"
echo "首选模式: $(head -1 "$DRM/modes" 2>/dev/null)"
echo "模式总数: $(wc -l < "$DRM/modes" 2>/dev/null)"
if [ -f "$DATA/last_override_md5" ]; then
  echo "覆盖 md5: $(cat "$DATA/last_override_md5" 2>/dev/null)"
else
  echo "覆盖 md5: （无）"
fi
