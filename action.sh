#!/system/bin/sh
# 管理器「动作」按钮：在常用档位里轮换；指定档位用 action.sh --set <名字>
# 列出全部档位：action.sh --list
MODDIR=${0%/*}
DATA=/data/adb/kpad_dp_modes
SAFE="native 2160p30 1080p120 2160p24 1080p60"
CUR=$(cat "$DATA/current_profile" 2>/dev/null)
[ -n "$CUR" ] || CUR=native

case "$1" in
  --list)
    echo "== 当前: $CUR =="
    for f in "$MODDIR"/profiles/dtd/*.dtd; do
      n=$(basename "$f" .dtd)
      [ "$n" = "$CUR" ] && echo "  * $n" || echo "    $n"
    done
    [ "$CUR" = "native" ] && echo "  * native (原厂 EDID，自动清除覆盖)" || echo "    native (原厂 EDID，自动清除覆盖)"
    exit 0
    ;;
  --lane)
    case "$2" in
      auto|2lane|4lane|kpad)
        mkdir -p "$DATA"
        echo "$2" > "$DATA/lane_mode"
        echo "OK: 显示/带宽模式已切换为 $2"
        exit 0
        ;;
      *)
        echo "用法: action.sh --lane <auto|2lane|4lane|kpad>"
        exit 2
        ;;
    esac
    ;;
  --sync)
    case "$2" in
      on|off)
        sh "$MODDIR/bin/refresh_sync.sh" "$2"
        exit $?
        ;;
      *)
        echo "用法: action.sh --sync <on|off>"
        exit 2
        ;;
    esac
    ;;
  --set)
    [ -n "$2" ] || { echo "用法: action.sh --set <名字>"; exit 2; }
    NEXT="$2"
    ;;
  *)
    NEXT=""; PREV=""
    for p in $SAFE; do
      if [ "$PREV" = "$CUR" ]; then NEXT="$p"; break; fi
      PREV="$p"
    done
    [ -z "$NEXT" ] && NEXT=$(echo $SAFE | cut -d' ' -f1)
    ;;
esac

MODDIR="$MODDIR" sh "$MODDIR/bin/apply.sh" "$NEXT"
