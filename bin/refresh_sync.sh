#!/system/bin/sh
# refresh_sync.sh on | off | restore | apply <fps> | status
# 纯系统设置对齐 HyperOS 内屏高刷（不用 Frida，零注入风险）
DATA=/data/adb/kpad_dp_modes
STATE="$DATA/sync_refresh"
BACKUP="$DATA/refresh_backup"
mkdir -p "$DATA"

save_backup() {
  [ -f "$BACKUP" ] && return 0
  {
    echo "miui=$(settings get system miui_refresh_rate 2>/dev/null)"
    echo "user=$(settings get system user_refresh_rate 2>/dev/null)"
    echo "peak=$(settings get system peak_refresh_rate 2>/dev/null)"
    echo "min=$(settings get system min_refresh_rate 2>/dev/null)"
  } > "$BACKUP"
}

restore_backup() {
  [ -f "$BACKUP" ] || return 0
  while IFS='=' read -r k v; do
    [ -z "$k" ] && continue
    case "$k" in
      miui) key=miui_refresh_rate ;;
      user) key=user_refresh_rate ;;
      peak) key=peak_refresh_rate ;;
      min)  key=min_refresh_rate ;;
      *) continue ;;
    esac
    if [ -z "$v" ] || [ "$v" = "null" ]; then
      settings delete system "$key" 2>/dev/null
    else
      settings put system "$key" "$v" 2>/dev/null
    fi
  done < "$BACKUP"
  rm -f "$BACKUP"
}

apply_for_fps() {
  _fps="$1"
  [ -n "$_fps" ] || _fps=60
  save_backup
  if [ "$_fps" -ge 135 ] 2>/dev/null; then
    # 144Hz 档位：设 miui_refresh_rate=180 绕过 HyperOS floor(f/60)*60 降档
    settings put system miui_refresh_rate 180 2>/dev/null
    settings put system peak_refresh_rate 165.0 2>/dev/null
    settings put system min_refresh_rate 144.0 2>/dev/null
    echo "OK: 内屏高刷已对齐 144Hz 档（miui_refresh_rate=180）"
  elif [ "$_fps" -ge 110 ] 2>/dev/null; then
    settings put system miui_refresh_rate 120 2>/dev/null
    settings put system peak_refresh_rate 120.0 2>/dev/null
    settings put system min_refresh_rate 120.0 2>/dev/null
    echo "OK: 内屏高刷已对齐 120Hz 档（miui_refresh_rate=120）"
  else
    restore_backup
    echo "OK: 当前外接档位为 ${_fps}Hz，内屏已恢复原设置"
  fi
}

case "$1" in
  on)
    echo "on" > "$STATE"
    save_backup
    CUR=$(cat "$DATA/current_profile" 2>/dev/null)
    _fps=$(echo "$CUR" | awk '{if (match($0, /@[0-9]+$/)) print substr($0, RSTART+1); else if (match($0, /p[0-9]+$/)) print substr($0, RSTART+1)}')
    [ -n "$_fps" ] || _fps=60
    apply_for_fps "$_fps"
    ;;
  off)
    echo "off" > "$STATE"
    restore_backup
    echo "OK: 已关闭内屏高刷对齐并恢复原设置"
    ;;
  restore)
    restore_backup
    echo "OK: 已恢复内屏原刷新率设置"
    ;;
  apply)
    _st=$(cat "$STATE" 2>/dev/null)
    [ "$_st" = "on" ] || exit 0
    apply_for_fps "$2"
    ;;
  status|*)
    _st=$(cat "$STATE" 2>/dev/null)
    [ "$_st" = "on" ] || _st=off
    echo "内屏高刷对齐: $_st"
    echo "miui_refresh_rate=$(settings get system miui_refresh_rate 2>/dev/null)"
    echo "peak_refresh_rate=$(settings get system peak_refresh_rate 2>/dev/null)"
    echo "min_refresh_rate=$(settings get system min_refresh_rate 2>/dev/null)"
    ;;
esac
