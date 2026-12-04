#!/usr/bin/env bash
set -euo pipefail

AOSP_DIR="${1:?Path AOSP wajib diisi}"
OVERLAY_DIR="${2:?Path overlay wajib diisi}"
SKIP_CAMERA="${SKIP_CAMERA:-0}"

echo "=== Menerapkan patch JO92OS (mode perbaiki satu-satu) ==="

DEV_DIR="$AOSP_DIR/device/xiaomi/Mi8937"
CAM_DIR="$AOSP_DIR/device/xiaomi/mi8937-camera"
COMMON_DIR="$AOSP_DIR/device/xiaomi/mithorium-common"
VEND_DEV_DIR="$AOSP_DIR/vendor/xiaomi/Mi8937"
VEND_COMMON_DIR="$AOSP_DIR/vendor/xiaomi/mithorium-common"
GPS_HW_DIR="$AOSP_DIR/hardware/qcom/gps"
PRIMA_MK="$AOSP_DIR/vendor/qcom/opensource/wlan/prima/Android.mk"
KERNEL_DIR="$AOSP_DIR/kernel/xiaomi/mithorium-4.9"
ANT_PERM_DIR="$AOSP_DIR/external/ant-wireless/antradio-library"
LINEAGE_CFG_DIR="$AOSP_DIR/vendor/lineage/config"

# 1. Komentari baris terkait KernelSU dan sepolicy-legacy-um_mithorium
if [ -f "$COMMON_DIR/BoardConfigCommon.mk" ]; then
  if [ ! -f "$KERNEL_DIR/kernel/techpack/KernelSU/kernel/ksu.c" ]; then
    sed -i '/KernelSU/s/^/# /' "$COMMON_DIR/BoardConfigCommon.mk"
  fi
  sed -i '/sepolicy-legacy-um_mithorium/s/^/# /' "$COMMON_DIR/BoardConfigCommon.mk"
fi

# 2. Komentari blok math_lt PRODUCT_SHIPPING_API_LEVEL yang bikin Argument missing di AOSP 11
if [ -f "$COMMON_DIR/BoardConfigCommon.mk" ]; then
  python3 - "$COMMON_DIR/BoardConfigCommon.mk" <<'PYEOF'
import sys

path = sys.argv[1]
with open(path, "r", encoding="utf-8", errors="replace") as f:
    lines = f.readlines()

out = []
skip_block = False
for line in lines:
    s = line.lstrip()
    if "math_lt" in s and "PRODUCT_SHIPPING_API_LEVEL" in s and not s.startswith("#"):
        skip_block = True
        out.append(f"# [JO92OS] {line}")
        continue
    if skip_block:
        out.append(f"# [JO92OS] {line}")
        if s.startswith("endif"):
            skip_block = False
        continue
    out.append(line)

with open(path, "w", encoding="utf-8") as f:
    f.writelines(out)
PYEOF

  # 3. Rapikan sisa endif yatim / tidak seimbang
  python3 - "$COMMON_DIR/BoardConfigCommon.mk" <<'PYEOF'
import sys, re

path = sys.argv[1]
with open(path, "r", encoding="utf-8", errors="replace") as f:
    lines = f.readlines()

open_re = re.compile(r'^\s*(ifeq|ifneq|ifdef|ifndef)\b')
endif_re = re.compile(r'^\s*endif\b')

depth = 0
out = []

for idx, line in enumerate(lines, start=1):
    stripped = line.lstrip()
    if stripped.startswith("#"):
        out.append(line)
        continue
    if open_re.match(stripped):
        depth += 1
        out.append(line)
    elif endif_re.match(stripped):
        if depth > 0:
            depth -= 1
            out.append(line)
        else:
            out.append(f"# [JO92OS removed orphan endif at line {idx}] {line}")
    else:
        out.append(line)

while depth > 0:
    depth -= 1
    out.append("endif\n")

with open(path, "w", encoding="utf-8") as f:
    f.writelines(out)
PYEOF
fi

# 4. Sediakan header media/msm_media_info.h, media/msmb_camera-legacy.h, dan media/msmb_isp-legacy.h
if [ -d "$CAM_DIR" ]; then
  CAM_INC_ROOT="$CAM_DIR/camera/QCamera2/stack/common"
  mkdir -p "$CAM_INC_ROOT/media"

  FOUND_MSM_MEDIA=$(find "$AOSP_DIR/hardware" "$AOSP_DIR/vendor" "$AOSP_DIR/kernel" "$AOSP_DIR/system" -name "msm_media_info.h" 2>/dev/null | head -n 1 || true)
  if [ -n "$FOUND_MSM_MEDIA" ] && [ -f "$FOUND_MSM_MEDIA" ]; then
    cp "$FOUND_MSM_MEDIA" "$CAM_INC_ROOT/media/msm_media_info.h"
  else
    cat <<'EOF' > "$CAM_INC_ROOT/media/msm_media_info.h"
#ifndef __MSM_MEDIA_INFO_H__
#define __MSM_MEDIA_INFO_H__

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

static inline unsigned int VENUS_BUFFER_SIZE(
    int color_format, int width, int height) {
  (void)color_format;
  return (unsigned int)(width * height * 2);
}

static inline unsigned int VENUS_Y_STRIDE(int color_format, int width) {
  (void)color_format;
  return (unsigned int)width;
}

static inline unsigned int VENUS_UV_STRIDE(int color_format, int width) {
  (void)color_format;
  return (unsigned int)width;
}

static inline unsigned int VENUS_Y_SCANLINES(int color_format, int height) {
  (void)color_format;
  return (unsigned int)height;
}

static inline unsigned int VENUS_UV_SCANLINES(int color_format, int height) {
  (void)color_format;
  return (unsigned int)(height / 2);
}

#ifdef __cplusplus
}
#endif

#endif /* __MSM_MEDIA_INFO_H__ */
EOF
  fi

  FOUND_MSMB_CAM=$(find "$AOSP_DIR/hardware" "$AOSP_DIR/vendor" "$AOSP_DIR/kernel" "$AOSP_DIR/system" -name "msmb_camera-legacy.h" -o -name "msmb_camera.h" 2>/dev/null | head -n 1 || true)
  if [ -n "$FOUND_MSMB_CAM" ] && [ -f "$FOUND_MSMB_CAM" ]; then
    cp "$FOUND_MSMB_CAM" "$CAM_INC_ROOT/media/msmb_camera-legacy.h"
  else
    cat <<'EOF' > "$CAM_INC_ROOT/media/msmb_camera-legacy.h"
#ifndef __MSMB_CAMERA_LEGACY_H__
#define __MSMB_CAMERA_LEGACY_H__

#include <stdint.h>
#include <sys/ioctl.h>
#include <linux/videodev2.h>

#ifdef __cplusplus
extern "C" {
#endif

struct msm_v4l2_event_data {
  uint32_t command;
  uint32_t status;
  uint32_t session_id;
  uint32_t stream_id;
  uint32_t map_ioctl_ops;
  uint32_t map_buf_idx;
  uint32_t alloc_ioctl_ops;
  uint32_t v4l2_event_type;
  uint32_t v4l2_event_id;
  uint32_t handle;
  uint32_t data[16];
};

#ifdef __cplusplus
}
#endif

#endif /* __MSMB_CAMERA_LEGACY_H__ */
EOF
  fi

  FOUND_MSMB_ISP=$(find "$AOSP_DIR/hardware" "$AOSP_DIR/vendor" "$AOSP_DIR/kernel" "$AOSP_DIR/system" -name "msmb_isp-legacy.h" -o -name "msmb_isp.h" 2>/dev/null | head -n 1 || true)
  if [ -n "$FOUND_MSMB_ISP" ] && [ -f "$FOUND_MSMB_ISP" ]; then
    cp "$FOUND_MSMB_ISP" "$CAM_INC_ROOT/media/msmb_isp-legacy.h"
  else
    cat <<'EOF' > "$CAM_INC_ROOT/media/msmb_isp-legacy.h"
#ifndef __MSMB_ISP_LEGACY_H__
#define __MSMB_ISP_LEGACY_H__

#include <stdint.h>
#include <sys/ioctl.h>
#include <linux/videodev2.h>

#ifdef __cplusplus
extern "C" {
#endif

struct msm_vfe_cfg_cmd2 {
  uint16_t num_cfg;
  uint16_t cmd_len;
  void *cfg_data;
  void *cmd_buf;
};

#ifdef __cplusplus
}
#endif

#endif /* __MSMB_ISP_LEGACY_H__ */
EOF
  fi

  if [ "$SKIP_CAMERA" = "1" ]; then
    find "$CAM_DIR" -name "Android.mk" -exec sh -c 'printf "# Temporarily disabled by JO92OS\n" > "$1"' _ {} \;
  fi
fi

# 5. Sediakan stub vendor/lineage/config/device_framework_matrix.xml
mkdir -p "$LINEAGE_CFG_DIR"
cat <<'EOF' > "$LINEAGE_CFG_DIR/device_framework_matrix.xml"
<compatibility-matrix version="1.0" type="framework">
</compatibility-matrix>
EOF

# 6. Sediakan file stub com.dsi.ant.antradio_library.xml
mkdir -p "$ANT_PERM_DIR"
cat <<'EOF' > "$ANT_PERM_DIR/com.dsi.ant.antradio_library.xml"
<?xml version="1.0" encoding="utf-8"?>
<permissions>
    <library name="com.dsi.ant.antradio_library"
             file="/system/framework/com.dsi.ant.antradio_library.jar"/>
</permissions>
EOF

# 7. Hindari error AndroidKernelModule.mk di wlan/prima/Android.mk
if [ -f "$PRIMA_MK" ] && [ ! -f "$AOSP_DIR/device/qcom/common/dlkm/AndroidKernelModule.mk" ]; then
  python3 - "$PRIMA_MK" <<'PYEOF'
import sys

path = sys.argv[1]
with open(path, "r", encoding="utf-8", errors="replace") as f:
    lines = f.readlines()

out = [
    f"# [JO92OS] {line}" if ("AndroidKernelModule.mk" in line and not line.lstrip().startswith("#")) else line
    for line in lines
]

with open(path, "w", encoding="utf-8") as f:
    f.writelines(out)
PYEOF
fi

# 8. Cegah bentrok modul GPS (libloc_core)
if [ -d "$GPS_HW_DIR" ]; then
  find "$GPS_HW_DIR" -name "Android.mk" -exec sh -c 'printf "# Disabled by JO92OS\n" > "$1"' _ {} \;
fi

# 9. Bersihkan referensi library & komponen Lineage/QTI yang tidak ada di AOSP murni
for target_dir in "$DEV_DIR" "$CAM_DIR" "$COMMON_DIR" "$VEND_DEV_DIR" "$VEND_COMMON_DIR"; do
  if [ -d "$target_dir" ]; then
    python3 - "$target_dir" <<'PYEOF'
import os, re, sys

root = sys.argv[1]
bad_tokens = [
    "libgui_vendor",
    "libqti_vndfwk_detect",
    "qti_vndfwk_detect",
    "libqdMetaData",
    "qdMetaData",
    "libqservice",
    "vendor/lineage/",
]

for dirpath, _, filenames in os.walk(root):
    for fn in filenames:
        if not fn.endswith((".mk", ".bp")):
            continue
        fp = os.path.join(dirpath, fn)
        try:
            with open(fp, "r", encoding="utf-8", errors="replace") as f:
                text = f.read()
        except OSError:
            continue
        if not any(tok in text for tok in bad_tokens):
            continue
        lines = text.splitlines(keepends=True)
        new_lines = []
        for line in lines:
            if any(tok in line for tok in bad_tokens):
                if fn.endswith(".bp"):
                    cleaned = line
                    for tok in bad_tokens:
                        if tok != "vendor/lineage/":
                            cleaned = re.sub(r'\s*"?' + re.escape(tok) + r'"?,?', '', cleaned)
                    new_lines.append(cleaned)
                else:
                    s = line.lstrip()
                    if not s.startswith("#"):
                        new_lines.append(f"# [JO92OS] {line}")
                    else:
                        new_lines.append(line)
            else:
                new_lines.append(line)
        new_text = "".join(new_lines)
        if new_text != text:
            with open(fp, "w", encoding="utf-8") as f:
                f.write(new_text)
PYEOF
  fi
done

# 10. Perbaiki C_INCLUDES yang diawali '/' langsung pada mi8937-camera
if [ -d "$CAM_DIR" ]; then
  python3 - "$CAM_DIR" <<'PYEOF'
import os, re, sys

root = sys.argv[1]
bad_tokens = ["/libstagefrighthw", "/mm-core/inc", "/libqservice"]

for dirpath, _, filenames in os.walk(root):
    for fn in filenames:
        if not fn.endswith(".mk"):
            continue
        fp = os.path.join(dirpath, fn)
        try:
            with open(fp, "r", encoding="utf-8", errors="replace") as f:
                text = f.read()
        except OSError:
            continue
        if not any(tok in text for tok in bad_tokens):
            continue
        new_text = text
        for tok in bad_tokens:
            new_text = re.sub(r'(?<!\w)' + re.escape(tok) + r'(?=\s|$)', '', new_text)
        if new_text != text:
            with open(fp, "w", encoding="utf-8") as f:
                f.write(new_text)
PYEOF
fi

# 11. Bersihkan dependensi modul Lineage di Android.bp
for bp_file in \
  "$COMMON_DIR/parts/Android.bp" \
  "$COMMON_DIR/libshim/Android.bp" \
  "$DEV_DIR/touch/Android.bp"
do
  if [ -f "$bp_file" ]; then
    python3 - "$bp_file" <<'PYEOF'
import sys, re

path = sys.argv[1]
with open(path, "r", encoding="utf-8", errors="replace") as f:
    content = f.read()

for mod in [
    r'org\.lineageos\.settings\.resources',
    r'libgui_vendor',
    r'vendor\.lineage\.touch@1\.0',
    r'telephony-ext',
    r'libqti_vndfwk_detect',
    r'libqdMetaData',
    r'libqservice',
]:
    content = re.sub(r'\s*"' + mod + r'",?', '', content)

with open(path, "w", encoding="utf-8") as f:
    f.write(content)
PYEOF
  fi
done

# 12. Bersihkan referensi telephony-ext di file .mk dan .bp
for target_dir in "$DEV_DIR" "$COMMON_DIR" "$VEND_DEV_DIR" "$VEND_COMMON_DIR"; do
  if [ -d "$target_dir" ]; then
    python3 - "$target_dir" <<'PYEOF'
import os, re, sys

root = sys.argv[1]
for dirpath, _, filenames in os.walk(root):
    for fn in filenames:
        if not fn.endswith((".mk", ".bp")):
            continue
        fp = os.path.join(dirpath, fn)
        try:
            with open(fp, "r", encoding="utf-8", errors="replace") as f:
                text = f.read()
        except OSError:
            continue
        if "telephony-ext" not in text:
            continue
        lines = text.splitlines(keepends=True)
        new_lines = []
        for line in lines:
            if "telephony-ext" in line:
                if fn.endswith(".bp"):
                    new_lines.append(re.sub(r'\s*"?telephony-ext"?,?', '', line))
                else:
                    s = line.lstrip()
                    new_lines.append(f"# [JO92OS] {line}" if not s.startswith("#") else line)
            else:
                new_lines.append(line)
        new_text = "".join(new_lines)
        if new_text != text:
            with open(fp, "w", encoding="utf-8") as f:
                f.write(new_text)
PYEOF
  fi
done

# 13. Komentari include rootdir/kernel_build.mk yang tidak ada di Mi8937/Android.mk
mkdir -p "$DEV_DIR/rootdir"
printf "# Stub by JO92OS\n" > "$DEV_DIR/rootdir/kernel_build.mk"
if [ -f "$DEV_DIR/Android.mk" ]; then
  python3 - "$DEV_DIR/Android.mk" <<'PYEOF'
import sys

path = sys.argv[1]
with open(path, "r", encoding="utf-8", errors="replace") as f:
    lines = f.readlines()

out = [
    f"# [JO92OS] {line}" if ("rootdir/kernel_build.mk" in line and not line.lstrip().startswith("#")) else line
    for line in lines
]

with open(path, "w", encoding="utf-8") as f:
    f.writelines(out)
PYEOF
fi

# 14. Buat produk AOSP murni aosp_Mi8937.mk & daftarkan ke AndroidProducts.mk
if [ -d "$DEV_DIR" ]; then
  cat <<'EOF' > "$DEV_DIR/aosp_Mi8937.mk"
$(call inherit-product, $(SRC_TARGET_DIR)/product/core_minimal.mk)
$(call inherit-product, device/xiaomi/Mi8937/device.mk)

PRODUCT_NAME := aosp_Mi8937
PRODUCT_DEVICE := Mi8937
PRODUCT_BRAND := Xiaomi
PRODUCT_MANUFACTURER := Xiaomi
PRODUCT_MODEL := Redmi Note 5A Lite
PRODUCT_GMS_CLIENTID_BASE := android-xiaomi

TARGET_SUPPORTS_64_BIT_APPS := false
EOF

  cat <<'EOF' > "$DEV_DIR/AndroidProducts.mk"
PRODUCT_MAKEFILES := \
    $(LOCAL_DIR)/aosp_Mi8937.mk

COMMON_LUNCH_CHOICES := \
    aosp_Mi8937-user \
    aosp_Mi8937-userdebug \
    aosp_Mi8937-eng
EOF
else
  echo "ERROR: Folder $DEV_DIR tidak ditemukan!"
  exit 1
fi

# 15. Salin bootanimation.zip jika tersedia di overlay/JO92OS/
if [ -f "$OVERLAY_DIR/bootanimation.zip" ]; then
  mkdir -p "$AOSP_DIR/vendor/jo92os/prebuilt/media"
  cp "$OVERLAY_DIR/bootanimation.zip" "$AOSP_DIR/vendor/jo92os/prebuilt/media/bootanimation.zip"
fi

# 16. Buat makefile JO92OS untuk properti & optimasi low-RAM ugglite (RAM 2GB)
mkdir -p "$AOSP_DIR/vendor/jo92os"
cat <<'EOF' > "$AOSP_DIR/vendor/jo92os/jo92os.mk"
PRODUCT_SYSTEM_PROPERTIES += \
    ro.jo92os.version=1.0-A11 \
    ro.jo92os.codename=JO92OS \
    ro.build.display.id=JO92OS-11-ugglite \
    ro.config.low_ram=true \
    dalvik.vm.heapstartsize=8m \
    dalvik.vm.heapgrowthlimit=128m \
    dalvik.vm.heapsize=256m

ifneq ($(wildcard vendor/jo92os/prebuilt/media/bootanimation.zip),)
PRODUCT_COPY_FILES += \
    vendor/jo92os/prebuilt/media/bootanimation.zip:system/media/bootanimation.zip
endif
EOF

# 17. Sertakan jo92os.mk di akhir device.mk Mi8937
for dev_mk in \
  "$AOSP_DIR/device/xiaomi/ugglite/device.mk" \
  "$AOSP_DIR/device/xiaomi/Mi8937/ugglite.mk" \
  "$AOSP_DIR/device/xiaomi/Mi8937/device.mk"
do
  if [ -f "$dev_mk" ]; then
    if ! grep -q "vendor/jo92os/jo92os.mk" "$dev_mk"; then
      echo "" >> "$dev_mk"
      echo '$(call inherit-product-if-exists, vendor/jo92os/jo92os.mk)' >> "$dev_mk"
    fi
  fi
done

echo "=== Selesai menerapkan patch JO92OS ==="
