#!/system/bin/sh
MODDIR=${0%/*}
. "$MODDIR/bin/common.sh"
sleep 15
ensure_dirs
ensure_debugfs
P=$(cat "$DATA/current_profile" 2>/dev/null)
[ -n "$P" ] || P=native
# 开机若为 native，只确保覆盖处于清除状态，不写入任何旧 EDID
if [ "$P" = "native" ]; then
  clear_override >> "$DATA/log/apply.log" 2>&1
else
  MODDIR="$MODDIR" sh "$MODDIR/bin/apply.sh" "$P" >> "$DATA/log/apply.log" 2>&1
fi
