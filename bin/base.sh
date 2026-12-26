#!/system/bin/sh
# base.sh list | save <名字> | use <名字>
# 管理已缓存的显示设备基准 EDID（通常已自动缓存，无需手动维护）
MODDIR=${MODDIR:-$(cd "$(dirname "$0")/.." 2>/dev/null && pwd)}
. "$MODDIR/bin/common.sh"
ensure_dirs

case "$1" in
  list)
    echo "== 已缓存的显示设备基准 =="
    _cur_md5=$(edid_md5 "$ORIG" 2>/dev/null)
    _found=0
    for f in "$BASES"/*.bin; do
      [ -e "$f" ] || continue
      _found=1
      n=$(basename "$f" .bin)
      m=$(edid_md5 "$f")
      sz=$(wc -c < "$f" 2>/dev/null | tr -d ' ')
      cur=""
      [ -n "$_cur_md5" ] && [ "$m" = "$_cur_md5" ] && cur="  <== 当前"
      echo "  $n  (${sz}B)  $m$cur"
    done
    [ "$_found" = "0" ] && echo "  （暂无缓存，接入设备并切换档位后会自动生成）"
    ;;
  save)
    [ -n "$2" ] || { echo "用法: base.sh save <名字>"; exit 2; }
    if capture_real_edid 1; then
      cp -f "$ORIG" "$BASES/$2.bin"
      echo "OK: 已保存 bases/$2.bin (${CAPTURED_SIZE} 字节, 指纹 $CAPTURED_FP)"
    else
      echo "ERR: 读不到真实 EDID（请先拔插一次 HDMI 线或在 native 状态下重试）"
      exit 1
    fi
    ;;
  use)
    [ -n "$2" ] || { echo "用法: base.sh use <名字>"; exit 2; }
    [ -s "$BASES/$2.bin" ] || { echo "ERR: 没有 bases/$2.bin"; exit 1; }
    cp -f "$BASES/$2.bin" "$ORIG"
    echo "$2" > "$DATA/current_sink"
    echo "OK: 基准已切换为 $2（重新选一次档位即生效）"
    ;;
  *)
    echo "用法: base.sh list | save <名字> | use <名字>"
    exit 2
    ;;
esac
