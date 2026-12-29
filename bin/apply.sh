#!/system/bin/sh
# apply.sh <profile> [node_dir]
# profile: native 或 profiles/dtd/<name>.dtd 里的任意档位
MODDIR=${MODDIR:-$(cd "$(dirname "$0")/.." 2>/dev/null && pwd)}
. "$MODDIR/bin/common.sh"

P="$1"
[ -n "$2" ] && NODE="$2" && OVERRIDE="$NODE/edid_override"

ensure_dirs
ensure_debugfs

case "$P" in
  "")
    echo "用法: apply.sh <档位|native>"
    exit 2
    ;;
  native)
    if [ ! -e "$OVERRIDE" ]; then
      echo "ERR: $OVERRIDE 不存在（debugfs 未挂载或 DP 未注册）"
      exit 3
    fi
    clear_override || { echo "ERR: 清除 edid_override 失败"; exit 7; }
    echo "native" > "$DATA/current_profile"
    # 尝试顺手刷新一次真实 EDID 缓存（不阻断恢复）
    if [ -w "$DRM/status" ]; then
      echo detect > "$DRM/status" 2>/dev/null || true
    fi
    sleep 0.1
    if capture_real_edid 0; then
      echo "OK: 已恢复原厂 EDID（已清除覆盖，识别设备 $CAPTURED_FP / ${CAPTURED_SIZE}B）"
    else
      echo "OK: 已恢复原厂 EDID（已清除覆盖）"
    fi
    [ -f "$MODDIR/bin/refresh_sync.sh" ] && sh "$MODDIR/bin/refresh_sync.sh" restore
    echo "提示：拔插一次 HDMI 线生效（DP 只在热插拔时重读 EDID）"
    exit 0
    ;;
esac

[ -e "$OVERRIDE" ] || { echo "ERR: $OVERRIDE 不存在（debugfs 未挂载或 DP 未注册）"; exit 3; }

# 仅在当前未覆盖（override_size==0）或尚无基准时才自动采集真实 EDID；
# 已在覆盖状态下切换档位时直接复用已保存基准 $ORIG，避免中途清覆盖触发状态抖动
_ov_bytes=$(override_size)
if [ "${_ov_bytes:-0}" -eq 0 ] || [ ! -s "$ORIG" ] || ! is_valid_edid "$ORIG"; then
  capture_real_edid 0
  _cap_rc=$?
  if [ "$_cap_rc" -eq 0 ]; then
    BASE_MSG="自动采集设备 $CAPTURED_FP（${CAPTURED_SIZE} 字节）"
  elif [ -s "$ORIG" ] && is_valid_edid "$ORIG"; then
    _fp=$(edid_fingerprint "$ORIG")
    BASE_MSG="沿用缓存基准 ${_fp}（内核未重读 DDC，若刚换新设备请先切 native 拔插一次）"
  else
    if [ "$_cap_rc" -eq 10 ]; then
      echo "ERR: 内核仍返回旧覆盖值，请先拔插一次 HDMI 线让系统读取新设备 EDID"
    else
      echo "ERR: 未检测到外接显示设备 EDID，请确认 HDMI/DP 已连接"
    fi
    exit 4
  fi
else
  _fp=$(edid_fingerprint "$ORIG")
  BASE_MSG="沿用当前设备基准 ${_fp}（若已更换显示设备请先切 native 拔插一次）"
fi

sum128() {
  od -An -tu1 -v -N 128 "$1" | tr -s ' \n' '  ' | awk '{for(i=1;i<=NF;i++)t+=$i} END{print t%256}'
}

build() {
  case "$1" in
    */*|*..*) return 1 ;;
  esac
  DTD="$MODDIR/profiles/dtd/$1.dtd"
  [ -s "$DTD" ] || DTD="$DATA/auto_dtd/$1.dtd"
  if [ ! -s "$DTD" ] && [ -f "$MODDIR/bin/edid_info.sh" ]; then
    MODDIR="$MODDIR" sh "$MODDIR/bin/edid_info.sh" >/dev/null 2>&1
    DTD="$DATA/auto_dtd/$1.dtd"
  fi
  [ -s "$DTD" ] || return 1
  _dsz=$(wc -c < "$DTD" 2>/dev/null | tr -d ' ')
  [ "$_dsz" = "18" ] || return 1
  head -c 54 "$ORIG" > "$DATA/edid_new.bin" || return 1
  cat "$DTD" >> "$DATA/edid_new.bin" || return 1
  tail -c +73 "$ORIG" >> "$DATA/edid_new.bin" || return 1
  s=$(od -An -tu1 -v -N 127 "$DATA/edid_new.bin" | tr -s ' \n' '  ' | awk '{for(i=1;i<=NF;i++)t+=$i} END{print t%256}')
  cs=$(( (256 - s) % 256 ))
  oct=$(printf '%03o' "$cs")
  printf "\\$oct" | dd of="$DATA/edid_new.bin" bs=1 seek=127 count=1 conv=notrunc 2>/dev/null
  [ "$(sum128 "$DATA/edid_new.bin")" = "0" ] || return 2
}

build "$P" || { echo "ERR: 未知档位或生成失败: $P"; exit 6; }

cat "$DATA/edid_new.bin" > "$OVERRIDE" || { echo "ERR: 写 edid_override 失败"; exit 7; }
_new_size=$(wc -c < "$DATA/edid_new.bin" 2>/dev/null | tr -d ' ')
_new_md5=$(edid_md5 "$DATA/edid_new.bin")
echo "$P" > "$DATA/current_profile"
echo "1" > "$DATA/override_active"
echo "$_new_md5" > "$DATA/last_override_md5"
echo "OK: 已切换到 $P （${_new_size} 字节, md5 $_new_md5）"
echo "基准: $BASE_MSG"
_fps=$(echo "$P" | awk '{if (match($0, /@[0-9]+$/)) print substr($0, RSTART+1); else if (match($0, /p[0-9]+$/)) print substr($0, RSTART+1)}')
if [ -n "$_fps" ] && [ -f "$MODDIR/bin/refresh_sync.sh" ]; then
  sh "$MODDIR/bin/refresh_sync.sh" apply "$_fps"
fi
echo "提示：拔插一次 HDMI 线生效（DP 只在热插拔时重读 EDID）"
