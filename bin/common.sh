#!/system/bin/sh
# 公共路径与免手动采集辅助函数（K Pad DP 档位解锁）
DATA=/data/adb/kpad_dp_modes
BASES="$DATA/bases"
DRM=/sys/class/drm/card0-DP-1
EDID="$DRM/edid"
NODE=/sys/kernel/debug/dri/0/DP-1
OVERRIDE="$NODE/edid_override"
ORIG="$DATA/edid_original.bin"

ensure_dirs() {
  mkdir -p "$DATA" "$BASES" "$DATA/log"
}

ensure_debugfs() {
  [ -d /sys/kernel/debug/dri ] || mount -t debugfs debugfs /sys/kernel/debug 2>/dev/null
}

edid_md5() {
  [ -s "$1" ] || return 1
  md5sum "$1" 2>/dev/null | cut -d' ' -f1
}

is_valid_edid() {
  [ -s "$1" ] || return 1
  _sz=$(wc -c < "$1" 2>/dev/null)
  [ "${_sz:-0}" -ge 128 ] || return 1
  _hdr=$(head -c 4 "$1" 2>/dev/null | od -An -tx1 2>/dev/null | tr -d ' \n')
  [ "$_hdr" = "00ffffff" ]
}

# 生成稳定设备指纹: PNP_PROD_SERIAL (若解析失败则退回 md5 前8位)
edid_fingerprint() {
  _f="$1"
  [ -s "$_f" ] || return 1
  _fp=$(od -An -tu1 -v -j 8 -N 8 "$_f" 2>/dev/null | awk '
    {for(i=1;i<=NF;i++) b[++n]=$i}
    END{
      if(n<8){exit 1}
      m=b[1]*256+b[2]
      c1=int(m/1024)%32+64
      c2=int(m/32)%32+64
      c3=m%32+64
      if(c1<65||c1>90||c2<65||c2>90||c3<65||c3>90){exit 1}
      prod=sprintf("%02x%02x",b[4],b[3])
      ser=sprintf("%02x%02x%02x%02x",b[8],b[7],b[6],b[5])
      printf "%c%c%c_%s_%s",c1,c2,c3,prod,ser
    }')
  if [ -n "$_fp" ]; then
    echo "$_fp"
  else
    _m=$(edid_md5 "$_f" | cut -c1-8)
    echo "edid_${_m:-unknown}"
  fi
}

# 清除 debugfs edid_override，恢复内核读取真实 EDID
# 注意：K Pad 内核不接受带换行的 "reset\n"（会返回 rc=1），必须使用无换行的 "reset" 或空截断
clear_override() {
  ensure_debugfs
  if [ -e "$OVERRIDE" ]; then
    printf 'reset' > "$OVERRIDE" 2>/dev/null || : > "$OVERRIDE" 2>/dev/null || return 1
    _left=$(wc -c < "$OVERRIDE" 2>/dev/null | tr -d ' ')
    if [ "${_left:-0}" -gt 0 ]; then
      : > "$OVERRIDE" 2>/dev/null || return 1
    fi
    _left=$(wc -c < "$OVERRIDE" 2>/dev/null | tr -d ' ')
    [ "${_left:-0}" -eq 0 ] || return 1
  fi
  rm -f "$DATA/override_active" "$DATA/last_override_md5"
  return 0
}

# 读取内核当前 edid_override 的实际字节数（>0 表示仍在覆盖中）
override_size() {
  ensure_debugfs
  if [ -r "$OVERRIDE" ]; then
    wc -c < "$OVERRIDE" 2>/dev/null | tr -d ' '
  else
    echo 0
  fi
}

# 尝试自动读取当前连接设备的真实 EDID 并更新缓存（避免把覆盖值误存为真实值）
# 返回码:
#   0  = 成功读取并更新真实 EDID（输出变量 CAPTURED_FP / CAPTURED_SIZE / CAPTURED_SRC=live）
#   10 = 覆盖刚清除，内核尚未重读 DDC（需拔插一次），已保留原缓存
#   11 = 当前未连接或读不到有效 EDID
capture_real_edid() {
  _force="${1:-0}"
  ensure_dirs
  _tmp="$DATA/.edid_probe.bin"
  _old_ov_md5=$(cat "$DATA/last_override_md5" 2>/dev/null)
  _ov_active=0
  [ -f "$DATA/override_active" ] && _ov_active=1
  _ov_bytes=$(override_size)
  [ "${_ov_bytes:-0}" -gt 0 ] && _ov_active=1

  # 第一次直接尝试读取
  rm -f "$_tmp"
  if [ -r "$EDID" ]; then
    cat "$EDID" > "$_tmp" 2>/dev/null
  fi
  _probe_md5=$(edid_md5 "$_tmp" 2>/dev/null)

  # 若当前处于覆盖状态（或读到的仍是上次覆盖值），先清除覆盖再尝试重读
  if [ "$_ov_active" = "1" ] || { [ -n "$_old_ov_md5" ] && [ "$_probe_md5" = "$_old_ov_md5" ]; } || [ "$_force" = "1" ]; then
    if [ "$_ov_active" = "1" ] || { [ -n "$_old_ov_md5" ] && [ "$_probe_md5" = "$_old_ov_md5" ]; }; then
      clear_override || true
      # 尝试通知 DRM 软重测（若内核支持）
      if [ -w "$DRM/status" ]; then
        echo detect > "$DRM/status" 2>/dev/null || true
      fi
      sleep 0.2
      rm -f "$_tmp"
      [ -r "$EDID" ] && cat "$EDID" > "$_tmp" 2>/dev/null
      _probe_md5=$(edid_md5 "$_tmp" 2>/dev/null)
      if [ -n "$_old_ov_md5" ] && [ "$_probe_md5" = "$_old_ov_md5" ]; then
        rm -f "$_tmp"
        CAPTURED_SRC="cached"
        return 10
      fi
    fi
  fi

  if ! is_valid_edid "$_tmp"; then
    rm -f "$_tmp"
    CAPTURED_SRC="none"
    return 11
  fi

  CAPTURED_FP=$(edid_fingerprint "$_tmp")
  CAPTURED_SIZE=$(wc -c < "$_tmp" 2>/dev/null | tr -d ' ')
  CAPTURED_MD5=$(edid_md5 "$_tmp")
  CAPTURED_SRC="live"

  # 按设备指纹自动缓存，并同步为当前基准 EDID
  cp -f "$_tmp" "$BASES/${CAPTURED_FP}.bin"
  cp -f "$_tmp" "$ORIG"
  echo "$CAPTURED_FP" > "$DATA/current_sink"
  rm -f "$_tmp"
  return 0
}
