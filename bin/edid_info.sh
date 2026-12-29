#!/system/bin/sh
# edid_info.sh — 解析当前设备 EDID（block 0 / CEA-861 / DisplayID），默认使用 CVT-RB v2 窄消隐生成时序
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

if [ -z "$TARGET" ] && [ -s "$ORIG" ] && is_valid_edid "$ORIG"; then
  TARGET="$ORIG"
  SRC="cached"
fi

# 带宽检测模式（默认 2lane 360 MHz 最稳；auto 从 dmesg 实时读取）
LANE_MODE=$(cat "$DATA/lane_mode" 2>/dev/null)
[ -n "$LANE_MODE" ] || LANE_MODE=2lane
MAX_PCLK=360
BW_SRC="default"
case "$LANE_MODE" in
  2lane)
    MAX_PCLK=360
    BW_SRC="manual"
    ;;
  4lane)
    MAX_PCLK=644
    BW_SRC="manual"
    ;;
  kpad)
    MAX_PCLK=644
    BW_SRC="kpad"
    ;;
  auto)
    _bw_khz=$(dmesg 2>/dev/null | awk -F'bandwidth:' '/\[DPTX\].*bandwidth:[0-9]+/{v=$2; sub(/[^0-9].*/,"",v); last=v} END{print last}')
    if [ -n "$_bw_khz" ] && [ "$_bw_khz" -gt 0 ] 2>/dev/null; then
      MAX_PCLK=$(( _bw_khz / 1000 ))
      [ "$MAX_PCLK" -gt 644 ] && MAX_PCLK=644
      BW_SRC="dmesg"
    fi
    ;;
  *)
    LANE_MODE=2lane
    MAX_PCLK=360
    BW_SRC="default"
    ;;
esac

SYNC_STATE=$(cat "$DATA/sync_refresh" 2>/dev/null)
[ "$SYNC_STATE" = "on" ] || SYNC_STATE=off

# 读取当前物理外接屏（TYPE_EXTERNAL）的实际输出分辨率与刷新率
ACTIVE_MODE=""
_dp_stat=$(cat "$DRM/status" 2>/dev/null)
if [ "$_dp_stat" = "connected" ]; then
  ACTIVE_MODE=$(dumpsys display 2>/dev/null | awk '
    /DisplayDeviceInfo\{/ && /type EXTERNAL/ {
      if (match($0, /[0-9]+ x [0-9]+/)) {
        res = substr($0, RSTART, RLENGTH)
        gsub(/ x /, "x", res)
        if (match($0, /renderFrameRate [0-9.]+/)) {
          fps = substr($0, RSTART+16, RLENGTH-16)
          ifps = int(fps + 0.5)
          print res "@" ifps
          exit
        }
      }
    }')
fi

_size=0; _fp=""; _md5=""
if [ -n "$TARGET" ]; then
  _size=$(wc -c < "$TARGET" 2>/dev/null | tr -d ' ')
  _fp=$(edid_fingerprint "$TARGET")
  _md5=$(edid_md5 "$TARGET")
fi

mkdir -p "$DATA/auto_dtd"
# 仅在读到有效 EDID 时清理旧的 auto_*.dtd，避免未插线打开 WebUI 时误删
[ -n "$TARGET" ] && rm -f "$DATA/auto_dtd"/auto_*.dtd 2>/dev/null
rm -f "$DATA/auto_dtd"/kpad_*.dtd 2>/dev/null

# 若无外接 EDID，仍生成 kpad 本体可输出列表
_od_in=""
if [ -n "$TARGET" ]; then
  _od_in=$(od -An -tu1 -v "$TARGET" 2>/dev/null)
fi

_raw=$(printf '%s\n' "$_od_in" | awk \
  -v src="$SRC" -v prof="$CUR" -v ov="$OV" -v sz="${_size:-0}" -v fp="$_fp" -v md5="$_md5" \
  -v maxp="$MAX_PCLK" -v lmode="$LANE_MODE" -v bwsrc="$BW_SRC" -v syncs="$SYNC_STATE" -v amode="$ACTIVE_MODE" '
function json_escape(s,   r) {
  r = s
  gsub(/\\/, "\\\\", r)
  gsub(/"/, "\\\"", r)
  return r
}
function store_mode(w, h, fps, pclk_10khz, origin, raw_oct,   key, i) {
  if (w < 320 || h < 240 || fps <= 0 || fps > 240) return
  key = w "x" h "@" fps
  if (key in idx) {
    i = idx[key]
    if (m_origin[i] != "DTD" && origin == "DTD") {
      m_pclk[i] = pclk_10khz
      m_origin[i] = "DTD"
      m_oct[i] = raw_oct
    }
    return
  }
  nm++
  idx[key] = nm
  m_k[nm] = key
  m_w[nm] = w
  m_h[nm] = h
  m_fps[nm] = fps
  m_pclk[nm] = pclk_10khz
  m_origin[nm] = origin
  if (raw_oct != "") {
    m_oct[nm] = raw_oct
  } else if (w <= 4095 && h <= 4095) {
    _oct = build_cvt_rb2_oct(w, h, fps)
    if (last_pclk_raw <= 65535) {
      m_oct[nm] = _oct
    } else {
      m_oct[nm] = ""
    }
    if (m_pclk[nm] <= 0) m_pclk[nm] = last_pclk_raw
  } else {
    m_oct[nm] = ""
  }
}
# CVT-RB v2 窄消隐（HBlank=80, HFP=8, HSync=32），直接内置省约 3% 带宽
# 精确 VESA CVT-RB v2 VBlank 公式：ceil((0.00046 * h * fps) / (1 - 0.00046 * fps))
function build_cvt_rb2_oct(w, h, fps,   hblank, hfp, hsync, vblank, vfp, vsync, htot, vtot, denom, vf, pclk, b0, b1, b2, b3, b4, b5, b6, b7, b8, b9, b10, b11, b12, b13, b14, b15, b16, b17, h_mm, v_mm) {
  hblank = 80; hfp = 8; hsync = 32
  vfp = 3; vsync = 8
  denom = 1.0 - 0.00046 * fps
  if (denom <= 0.1) denom = 0.1
  vf = (0.00046 * h * fps) / denom
  vblank = int(vf)
  if (vf > vblank) vblank++
  if (vblank < 23) vblank = 23
  htot = w + hblank
  vtot = h + vblank
  pclk = int((htot * vtot * fps) / 10000.0 + 0.5)
  last_pclk_raw = pclk
  if (pclk > 65535) pclk = 65535
  last_pclk = pclk
  h_mm = 600; v_mm = 340
  b0 = pclk % 256; b1 = int(pclk / 256)
  b2 = w % 256; b3 = hblank % 256
  b4 = int(w / 256) * 16 + (int(hblank / 256) % 16)
  b5 = h % 256; b6 = vblank % 256
  b7 = int(h / 256) * 16 + (int(vblank / 256) % 16)
  b8 = hfp % 256; b9 = hsync % 256
  b10 = (vfp % 16) * 16 + (vsync % 16)
  b11 = (int(hfp / 256) % 4) * 64 + (int(hsync / 256) % 4) * 16 + (int(vfp / 16) % 4) * 4 + (int(vsync / 16) % 4)
  b12 = h_mm % 256; b13 = v_mm % 256
  b14 = (int(h_mm / 256) % 16) * 16 + (int(v_mm / 256) % 16)
  b15 = 0; b16 = 0; b17 = 24
  return sprintf("%03o %03o %03o %03o %03o %03o %03o %03o %03o %03o %03o %03o %03o %03o %03o %03o %03o %03o",
    b0,b1,b2,b3,b4,b5,b6,b7,b8,b9,b10,b11,b12,b13,b14,b15,b16,b17)
}
function add_kpad_mode(w, h, fps,   key, oct) {
  if (w > 4095 || h > 4095) return
  key = w "x" h "@" fps
  if (key in kpad_seen) return
  oct = build_cvt_rb2_oct(w, h, fps)
  if (last_pclk_raw > 65535) return
  kpad_seen[key] = 1
  nk++
  k_k[nk] = key
  k_w[nk] = w
  k_h[nk] = h
  k_fps[nk] = fps
  k_pclk[nk] = last_pclk_raw
  k_oct[nk] = oct
}
function parse_dtd(off,   pclk, ha, hb, htot, va, vb, vtot, fps, oct, j) {
  if (off + 18 > n) return
  pclk = b[off+1] + b[off+2]*256
  if (pclk == 0) return
  if (int(b[off+18] / 128) == 1) return
  ha = b[off+3] + int(b[off+5]/16)*256
  hb = b[off+4] + (b[off+5]%16)*256
  va = b[off+6] + int(b[off+8]/16)*256
  vb = b[off+7] + (b[off+8]%16)*256
  htot = ha + hb; vtot = va + vb
  if (htot <= 0 || vtot <= 0) return
  fps = int((pclk * 10000.0) / (htot * vtot) + 0.5)
  oct = ""
  for (j = 1; j <= 18; j++) oct = oct (j>1?" ":"") sprintf("%03o", b[off+j])
  store_mode(ha, va, fps, pclk, "DTD", oct)
}
# DisplayID 扩展块 (tag 0x70) 解析：Type I (0x03) 与 Type VII (0x22)
function parse_displayid_block(base,   pay_len, pos, endpos, btag, blen, off, desc_end, raw_pclk, pclk10k, opts, ha, hb, va, vb, htot, vtot, fps) {
  if (base + 6 > n) return
  pay_len = b[base+3]
  if (pay_len <= 0 || base + 5 + pay_len > base + 126) pay_len = 121
  pos = base + 5
  endpos = base + 5 + pay_len
  while (pos + 3 <= endpos) {
    btag = b[pos+1]
    blen = b[pos+3]
    if (blen == 0) break
    if (btag == 3 || btag == 34) {
      # Type I (0x03): 10kHz 单位; Type VII (0x22): 1kHz 单位 (DisplayID 2.0)
      off = pos + 3
      desc_end = pos + 3 + blen
      while (off + 20 <= desc_end && off + 20 <= n) {
        raw_pclk = b[off+1] + b[off+2]*256 + b[off+3]*65536
        if (btag == 34) pclk10k = int((raw_pclk + 1) / 10.0 + 0.5)
        else pclk10k = raw_pclk + 1
        opts = b[off+4]
        ha = b[off+5] + b[off+6]*256 + 1
        hb = b[off+7] + b[off+8]*256 + 1
        va = b[off+13] + b[off+14]*256 + 1
        vb = b[off+15] + b[off+16]*256 + 1
        htot = ha + hb; vtot = va + vb
        if (int(opts / 16) % 2 == 0 && raw_pclk > 0 && htot > 0 && vtot > 0) {
          fps = int((pclk10k * 10000.0) / (htot * vtot) + 0.5)
          store_mode(ha, va, fps, pclk10k, "DID", "")
        }
        off += 20
      }
    }
    pos += 3 + blen
  }
}
function add_vic(v) {
  if (v == 1 || v == 2 || v == 3) store_mode(640, 480, 60, 0, "VIC", "")
  else if (v == 4) store_mode(1280, 720, 60, 0, "VIC", "")
  else if (v == 16) store_mode(1920, 1080, 60, 0, "VIC", "")
  else if (v == 17 || v == 18) store_mode(720, 576, 50, 0, "VIC", "")
  else if (v == 19) store_mode(1280, 720, 50, 0, "VIC", "")
  else if (v == 31) store_mode(1920, 1080, 50, 0, "VIC", "")
  else if (v == 32) store_mode(1920, 1080, 24, 0, "VIC", "")
  else if (v == 33) store_mode(1920, 1080, 25, 0, "VIC", "")
  else if (v == 34) store_mode(1920, 1080, 30, 0, "VIC", "")
  else if (v == 41 || v == 42 || v == 43) store_mode(1280, 720, 100, 0, "VIC", "")
  else if (v == 47 || v == 48) store_mode(1280, 720, 120, 0, "VIC", "")
  else if (v == 60) store_mode(1280, 720, 24, 0, "VIC", "")
  else if (v == 61) store_mode(1280, 720, 25, 0, "VIC", "")
  else if (v == 62) store_mode(1280, 720, 30, 0, "VIC", "")
  else if (v == 63) store_mode(1920, 1080, 120, 0, "VIC", "")
  else if (v == 64) store_mode(1920, 1080, 100, 0, "VIC", "")
  else if (v == 93) store_mode(3840, 2160, 24, 0, "VIC", "")
  else if (v == 94) store_mode(3840, 2160, 25, 0, "VIC", "")
  else if (v == 95) store_mode(3840, 2160, 30, 0, "VIC", "")
  else if (v == 96) store_mode(3840, 2160, 50, 0, "VIC", "")
  else if (v == 97) store_mode(3840, 2160, 60, 0, "VIC", "")
  else if (v == 98) store_mode(4096, 2160, 24, 0, "VIC", "")
  else if (v == 99) store_mode(4096, 2160, 25, 0, "VIC", "")
  else if (v == 100) store_mode(4096, 2160, 30, 0, "VIC", "")
  else if (v == 101) store_mode(4096, 2160, 50, 0, "VIC", "")
  else if (v == 102) store_mode(4096, 2160, 60, 0, "VIC", "")
  else if (v == 117) store_mode(3840, 2160, 100, 0, "VIC", "")
  else if (v == 118) store_mode(3840, 2160, 120, 0, "VIC", "")
}
function parse_std_timing(b1, b2,   w, asp, h, fps) {
  if ((b1 == 1 && b2 == 1) || (b1 == 0 && b2 == 0)) return
  w = (b1 + 31) * 8
  asp = int(b2 / 64)
  if (asp == 0) h = int(w * 10 / 16)
  else if (asp == 1) h = int(w * 3 / 4)
  else if (asp == 2) h = int(w * 4 / 5)
  else h = int(w * 9 / 16)
  fps = (b2 % 64) + 60
  store_mode(w, h, fps, 0, "STD", "")
}
{ for (i = 1; i <= NF; i++) b[++n] = $i }
END {
  name = ""
  if (n >= 128) {
    # 1. Established Timings
    e1 = b[36]; e2 = b[37]
    if (int(e1/32)%2) store_mode(640, 480, 60, 0, "STD", "")
    if (int(e1/1)%2)  store_mode(800, 600, 60, 0, "STD", "")
    if (int(e2/8)%2)  store_mode(1024, 768, 60, 0, "STD", "")
    # 2. Standard Timings
    for (s = 0; s < 8; s++) {
      off = 38 + s * 2
      if (off + 2 <= n) parse_std_timing(b[off+1], b[off+2])
    }
    # 3. Block 0 DTDs & monitor name
    for (slot = 0; slot < 4; slot++) {
      off = 54 + slot * 18
      if (off + 18 > n) break
      if (b[off+1] == 0 && b[off+2] == 0) {
        if (b[off+4] == 252) {
          sn = ""
          for (j = 5; j < 18; j++) {
            ch = b[off+j+1]
            if (ch == 10 || ch == 0) break
            if (ch >= 32 && ch <= 126) sn = sn sprintf("%c", ch)
          }
          gsub(/ +$/, "", sn)
          if (name == "") name = sn
        }
      } else {
        parse_dtd(off)
      }
    }
    # 4. Extension blocks: CEA-861 (0x02) & DisplayID (0x70)
    ext = (n >= 127) ? b[127] : 0
    for (e = 1; e <= ext; e++) {
      base = e * 128
      if (base + 128 > n) break
      if (b[base+1] == 2) {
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
      } else if (b[base+1] == 112) {
        parse_displayid_block(base)
      }
    }
  }

  # K Pad 本体驱动可输出的全部档位（最高 644 MHz，CVT-RB v2 窄消隐，含 2-lane 与 4-lane 档位）
  add_kpad_mode(4096, 2160, 60)
  add_kpad_mode(4096, 2160, 30)
  add_kpad_mode(3840, 2160, 60)
  add_kpad_mode(3840, 2160, 50)
  add_kpad_mode(3840, 2160, 30)
  add_kpad_mode(3840, 2160, 25)
  add_kpad_mode(3840, 2160, 24)
  add_kpad_mode(3840, 1600, 60)
  add_kpad_mode(3840, 1600, 30)
  add_kpad_mode(3840, 1080, 120)
  add_kpad_mode(3840, 1080, 60)
  add_kpad_mode(3440, 1440, 60)
  add_kpad_mode(3440, 1440, 30)
  add_kpad_mode(2560, 1600, 120)
  add_kpad_mode(2560, 1600, 60)
  add_kpad_mode(2560, 1440, 144)
  add_kpad_mode(2560, 1440, 120)
  add_kpad_mode(2560, 1440, 90)
  add_kpad_mode(2560, 1440, 60)
  add_kpad_mode(2560, 1440, 50)
  add_kpad_mode(2560, 1440, 30)
  add_kpad_mode(2560, 1080, 60)
  add_kpad_mode(1920, 1200, 60)
  add_kpad_mode(1920, 1080, 240)
  add_kpad_mode(1920, 1080, 165)
  add_kpad_mode(1920, 1080, 144)
  add_kpad_mode(1920, 1080, 120)
  add_kpad_mode(1920, 1080, 100)
  add_kpad_mode(1920, 1080, 60)
  add_kpad_mode(1920, 1080, 50)
  add_kpad_mode(1920, 1080, 24)
  add_kpad_mode(1280, 720, 120)
  add_kpad_mode(1280, 720, 60)
  add_kpad_mode(1280, 720, 50)

  for (i = 1; i <= nm; i++) if (m_oct[i] != "") printf "DTD|auto_%s|%s\n", m_k[i], m_oct[i]
  for (i = 1; i <= nk; i++) if (k_oct[i] != "") printf "DTD|kpad_%s|%s\n", k_k[i], k_oct[i]

  printf "JSON|{\"source\":\"%s\",\"profile\":\"%s\",\"override\":%s,\"size\":%d,\"fingerprint\":\"%s\",\"md5\":\"%s\",\"name\":\"%s\",\"max_pclk\":%d,\"lane_mode\":\"%s\",\"bw_src\":\"%s\",\"sync_refresh\":\"%s\",\"active_mode\":\"%s\",\"modes\":[",
    src, json_escape(prof), ov, sz, json_escape(fp), json_escape(md5), json_escape(name), maxp, json_escape(lmode), json_escape(bwsrc), json_escape(syncs), json_escape(amode)
  for (i = 1; i <= nm; i++) {
    printf "%s{\"p\":\"auto_%s\",\"k\":\"%s\",\"w\":%d,\"h\":%d,\"fps\":%d,\"mhz\":%.2f,\"src\":\"%s\"}",
      (i>1?",":""), json_escape(m_k[i]), json_escape(m_k[i]), m_w[i], m_h[i], m_fps[i], m_pclk[i]/100.0, m_origin[i]
  }
  printf "],\"kpad_modes\":["
  for (i = 1; i <= nk; i++) {
    printf "%s{\"p\":\"kpad_%s\",\"k\":\"%s\",\"w\":%d,\"h\":%d,\"fps\":%d,\"mhz\":%.2f,\"src\":\"RB2\"}",
      (i>1?",":""), json_escape(k_k[i]), json_escape(k_k[i]), k_w[i], k_h[i], k_fps[i], k_pclk[i]/100.0
  }
  printf "]}\n"
}')

printf '%s\n' "$_raw" | while IFS='|' read -r _type _name _octs; do
  if [ "$_type" = "DTD" ] && [ -n "$_name" ] && [ -n "$_octs" ]; then
    set -- $_octs
    if [ "$#" -eq 18 ]; then
      printf "\\$1\\$2\\$3\\$4\\$5\\$6\\$7\\$8\\$9\\${10}\\${11}\\${12}\\${13}\\${14}\\${15}\\${16}\\${17}\\${18}" > "$DATA/auto_dtd/${_name}.dtd"
    fi
  elif [ "$_type" = "JSON" ]; then
    printf '%s\n' "$_name"
  fi
done
rm -f "$DATA/.edid_info_probe.bin"
