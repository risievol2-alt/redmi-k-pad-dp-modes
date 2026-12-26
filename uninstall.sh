#!/system/bin/sh
MODDIR=${0%/*}
NODE=/sys/kernel/debug/dri/0/DP-1
if [ -e "$NODE/edid_override" ]; then
  printf 'reset\n' > "$NODE/edid_override" 2>/dev/null || : > "$NODE/edid_override" 2>/dev/null
fi
echo "- DP 覆盖已清除，重启后完全恢复原生"
