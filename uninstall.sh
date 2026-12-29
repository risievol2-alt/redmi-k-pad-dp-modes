#!/system/bin/sh
MODDIR=${0%/*}
NODE=/sys/kernel/debug/dri/0/DP-1
if [ -e "$NODE/edid_override" ]; then
  printf 'reset' > "$NODE/edid_override" 2>/dev/null || : > "$NODE/edid_override" 2>/dev/null
fi
[ -f "$MODDIR/bin/refresh_sync.sh" ] && sh "$MODDIR/bin/refresh_sync.sh" restore 2>/dev/null
echo "- DP 覆盖已清除，内屏刷新率已还原，重启后完全恢复原生"
