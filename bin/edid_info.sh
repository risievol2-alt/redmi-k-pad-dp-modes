#!/system/bin/sh
# edid_info.sh — 解析当前真实（或缓存）EDID，动态提取设备自带 DTD 并输出 JSON 给 WebUI
MODDIR=${MODDIR:-$(cd "$(dirname "$0")/.." 2>/dev/null && pwd)}
. "$MODDIR/bin/common.sh"

CUR=$(cat "$DATA/current_profile" 2>/dev/null)
[ -n "$CUR" ] || CUR=native
OV=false
[ -f "$DATA/override_active" ] && OV=true
_ov_bytes=$(override_size)
[ "${_ov_bytes:-0}" -gt 0 ] && OV=true

TARGET=""
SRC="none"
_ov_md5=$(cat "$DATA/last_override_md5" 2>/dev/null)

# 若当前未覆盖，优先直接读内核实时 EDID 并刷新缓存
if [ "$OV" = "false" ] && [ -r "$EDID" ]; then
  _tmp="$DATA/.edid_info_probe.bin"
  ensure_dirs
  cat "$EDID" > "$_tmp" 2>/dev/null
  if is_valid_edid "$_tmp"; then
    _pmd5=$(edid_md5 "$_tmp")
    if [ -z "$_ov_md5" ] || [ "$_pmd5" != "$_ov_md5" ]; then
      TARGET="$_tmp"
      SRC="live"
      _fp=$(edid_fingerprint "$_tmp")
      cp -f "$_tmp" "$BASES/${_fp}.bin" 2>/dev/null || true
      cp -f "$_tmp" "$ORIG" 2>/dev/null || true
      echo "$_fp" > "$DATA/current_sink" 2>/dev/null || true
    fi
  fi
fi

# 回退到已缓存的基准 EDID
if [ -z "$TARGET" ] && [ -s "$ORIG" ] && is_valid_edid "$ORIG"; then
  TARGET="$ORIG"
  SRC="cached"
fi

if [ -z "$TARGET" ]; then
  printf '{"source":"none","profile":"%s","override":%s,"size":0,"fingerprint":"","name":"","vics":[],"modes":[],"dtds":[]}\n' "$CUR" "$OV"
  exit 0
fi

_size=$(wc -c < "$TARGET" 2>/dev/null | tr -d ' ')
_fp=$(edid_fingerprint "$TARGET")
_md5=$(edid_md5 "$TARGET")

mkdir -p "$DATA/auto_dtd"
# 清理旧的动态 DTD，避免不同设备残留
rm -f "$DATA/auto_dtd"/*.dtd 2>/dev/null

# 列出动态提取出的 DTD，并输出 JSON
_json=$(od -An -tu1 -v "$TARGET" 2>/dev/null | awk \
  -v src="$SRC" -v prof="$CUR" -v ov="$OV" -v sz="$_size" -v fp="$_fp" -v md5="$_md5" '
function json_escape(s,   r) {
  r = s
  gsub(/\\/, "\\\\", r)
  gsub(/"/, "\\\"", r)
  return r
}
function add_vic(v) {
  if (v > 0 && !(v in seen_vic)) {
    seen_vic[v] = 1
    vics[++nv] = v
  }
}
function add_mode(w, h, fps,   key) {
  key = w "x" h "@" fps
  if (!(key in seen_mode)) {
    seen_mode[key] = 1
    modes[++nm] = key
  }
}
function parse_dtd(off,   pclk, ha, hb, htot, va, vb, vtot, fps, key, hex, j, mhz) {
  if (off + 18 > n) return
  pclk = b[off+1] + b[off+2]*256
  if (pclk == 0) return
  ha = b[off+3] + int(b[off+5]/16)*256
  hb = b[off+4] + (b[off+5]%16)*256
  va = b[off+6] + int(b[off+8]/16)*256
  vb = b[off+7] + (b[off+8]%16)*256
  htot = ha + hb
  vtot = va + vb
  if (htot <= 0 || vtot <= 0) return
  # 过滤隔行/异常高度（如 1920x540）
  if (ha < 320 || va < 240) return
  fps = int((pclk * 10000.0) / (htot * vtot) + 0.5)
  if (fps <= 0 || fps > 240) return
  # 判断隔行位 (byte 17 bit 7)
  if (int(b[off+18] / 128) == 1) return
  mhz = pclk / 100.0
  key = ha "x" va "@" fps
  add_mode(ha, va, fps)
  if (!(key in seen_dtd)) {
    seen_dtd[key] = 1
    hex = ""
    for (j = 1; j <= 18; j++) hex = hex sprintf("%02x", b[off+j])
    nd++
    dtd_k[nd] = key
    dtd_w[nd] = ha
    dtd_h[nd] = va
    dtd_fps[nd] = fps
    dtd_mhz[nd] = mhz
    dtd_hex[nd] = hex
  }
}
{
  for (i = 1; i <= NF; i++) b[++n] = $i
}
END {
  name = ""
  for (slot = 0; slot < 4; slot++) {
    off = 54 + slot * 18
    if (off + 18 > n) break
    if (b[off+1] == 0 && b[off+2] == 0) {
      if (b[off+4] == 252) {
        s = ""
        for (j = 5; j < 18; j++) {
          ch = b[off+j+1]
          if (ch == 10 || ch == 0) break
          if (ch >= 32 && ch <= 126) s = s sprintf("%c", ch)
        }
        gsub(/ +$/, "", s)
        if (name == "") name = s
      }
    } else {
      parse_dtd(off)
    }
  }

  ext = (n >= 127) ? b[127] : 0
  for (e = 1; e <= ext; e++) {
    base = e * 128
    if (base + 128 > n) break
    if (b[base+1] != 2) continue
    d_off = b[base+3]
    if (d_off >= 4 && d_off <= 127) {
      pos = 4
      while (pos < d_off) {
        hdr = b[base+pos+1]
        tag = int(hdr / 32)
        len = hdr % 32
        if (tag == 2) {
          for (j = 1; j <= len; j++) {
            raw = b[base+pos+1+j]
            if (raw >= 128 && raw <= 192) vic = raw - 128
            else vic = raw
            add_vic(vic)
          }
        }
        pos += 1 + len
      }
    }
    if (d_off > 0 && d_off < 110) {
      for (doff = base + d_off; doff + 18 <= base + 127; doff += 18) {
        if (b[doff+1] == 0 && b[doff+2] == 0) break
        parse_dtd(doff)
      }
    }
  }

  # 常见 CEA-861 VIC -> WxH@FPS 映射
  for (i = 1; i <= nv; i++) {
    v = vics[i]
    if (v == 1 || v == 2 || v == 3) add_mode(640, 480, 60)
    else if (v == 4) add_mode(1280, 720, 60)
    else if (v == 16) add_mode(1920, 1080, 60)
    else if (v == 17 || v == 18) add_mode(720, 576, 50)
    else if (v == 19) add_mode(1280, 720, 50)
    else if (v == 31) add_mode(1920, 1080, 50)
    else if (v == 32) add_mode(1920, 1080, 24)
    else if (v == 33) add_mode(1920, 1080, 25)
    else if (v == 34) add_mode(1920, 1080, 30)
    else if (v == 47 || v == 48) add_mode(1280, 720, 120)
    else if (v == 60) add_mode(1280, 720, 24)
    else if (v == 61) add_mode(1280, 720, 25)
    else if (v == 62) add_mode(1280, 720, 30)
    else if (v == 63) add_mode(1920, 1080, 120)
    else if (v == 64) add_mode(1920, 1080, 100)
    else if (v == 93) add_mode(3840, 2160, 24)
    else if (v == 94) add_mode(3840, 2160, 25)
    else if (v == 95) add_mode(3840, 2160, 30)
    else if (v == 96) add_mode(3840, 2160, 50)
    else if (v == 97) add_mode(3840, 2160, 60)
    else if (v == 100) add_mode(4096, 2160, 30)
    else if (v == 117) add_mode(3840, 2160, 100)
    else if (v == 118) add_mode(3840, 2160, 120)
  }

  printf "{\"source\":\"%s\",\"profile\":\"%s\",\"override\":%s,\"size\":%d,\"fingerprint\":\"%s\",\"md5\":\"%s\",\"name\":\"%s\",\"vics\":[",
    src, json_escape(prof), ov, sz, json_escape(fp), json_escape(md5), json_escape(name)
  for (i = 1; i <= nv; i++) printf "%s%d", (i>1?",":""), vics[i]
  printf "],\"modes\":["
  for (i = 1; i <= nm; i++) printf "%s\"%s\"", (i>1?",":""), json_escape(modes[i])
  printf "],\"dtds\":["
  for (i = 1; i <= nd; i++) {
    printf "%s{\"k\":\"%s\",\"w\":%d,\"h\":%d,\"fps\":%d,\"mhz\":%.2f,\"hex\":\"%s\"}",
      (i>1?",":""), json_escape(dtd_k[i]), dtd_w[i], dtd_h[i], dtd_fps[i], dtd_mhz[i], dtd_hex[i]
  }
  printf "]}\n"
}')

# 用纯 sh + printf 写入二进制 DTD（不依赖 strtonum，100% 兼容 Android toybox）
od -An -tu1 -v "$TARGET" 2>/dev/null | awk '
function emit_dtd(off,   pclk, ha, hb, htot, va, vb, vtot, fps, key, j) {
  if (off + 18 > n) return
  pclk = b[off+1] + b[off+2]*256
  if (pclk == 0) return
  ha = b[off+3] + int(b[off+5]/16)*256
  hb = b[off+4] + (b[off+5]%16)*256
  va = b[off+6] + int(b[off+8]/16)*256
  vb = b[off+7] + (b[off+8]%16)*256
  htot = ha + hb; vtot = va + vb
  if (htot <= 0 || vtot <= 0 || ha < 320 || va < 240) return
  if (int(b[off+18] / 128) == 1) return
  fps = int((pclk * 10000.0) / (htot * vtot) + 0.5)
  if (fps <= 0 || fps > 240) return
  key = "auto_" ha "x" va "@" fps
  if (!(key in seen)) {
    seen[key] = 1
    printf "%s", key
    for (j = 1; j <= 18; j++) printf " %03o", b[off+j]
    printf "\n"
  }
}
{ for (i = 1; i <= NF; i++) b[++n] = $i }
END {
  for (slot = 0; slot < 4; slot++) {
    off = 54 + slot * 18
    if (off + 18 > n) break
    if (!(b[off+1] == 0 && b[off+2] == 0)) emit_dtd(off)
  }
  ext = (n >= 127) ? b[127] : 0
  for (e = 1; e <= ext; e++) {
    base = e * 128
    if (base + 128 > n) break
    if (b[base+1] != 2) continue
    d_off = b[base+3]
    if (d_off > 0 && d_off < 110) {
      for (doff = base + d_off; doff + 18 <= base + 127; doff += 18) {
        if (b[doff+1] == 0 && b[doff+2] == 0) break
        emit_dtd(doff)
      }
    }
  }
}' | while read -r _k _o1 _o2 _o3 _o4 _o5 _o6 _o7 _o8 _o9 _o10 _o11 _o12 _o13 _o14 _o15 _o16 _o17 _o18; do
  [ -n "$_k" ] && printf "\\$_o1\\$_o2\\$_o3\\$_o4\\$_o5\\$_o6\\$_o7\\$_o8\\$_o9\\$_o10\\$_o11\\$_o12\\$_o13\\$_o14\\$_o15\\$_o16\\$_o17\\$_o18" > "$DATA/auto_dtd/${_k}.dtd"
done

printf '%s\n' "$_json"
rm -f "$DATA/.edid_info_probe.bin"
