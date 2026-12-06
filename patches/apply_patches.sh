#!/usr/bin/env bash
set -euo pipefail

AOSP_DIR="${1:?Path AOSP wajib diisi}"
OVERLAY_DIR="${2:?Path overlay wajib diisi}"

echo "=== Membuat kerangka AOSP minimal untuk JO92OS (ugglite_aosp) ==="

DEV_AOSP_DIR="$AOSP_DIR/device/xiaomi/ugglite_aosp"
VEND_AOSP_DIR="$AOSP_DIR/vendor/xiaomi/ugglite_aosp"
JO92OS_DIR="$AOSP_DIR/vendor/jo92os"
KERNEL_DIR="$AOSP_DIR/kernel/xiaomi/mithorium-4.9"

mkdir -p "$DEV_AOSP_DIR" "$VEND_AOSP_DIR" "$JO92OS_DIR"

# 0. Patch kompatibilitas host glibc >= 2.34 (SIGSTKSZ dinamis) pada ART fault_handler.cc
FAULT_HANDLER_CC="$AOSP_DIR/art/runtime/fault_handler.cc"
if [ -f "$FAULT_HANDLER_CC" ]; then
  python3 - "$FAULT_HANDLER_CC" <<'PYEOF'
import sys

path = sys.argv[1]
with open(path, "r", encoding="utf-8", errors="replace") as f:
    content = f.read()

marker = "// [JO92OS_SIGSTKSZ_PATCH]"
if marker not in content and "SIGSTKSZ" in content:
    patch_header = f"""{marker}
#include <signal.h>
#ifdef SIGSTKSZ
#undef SIGSTKSZ
#endif
#define SIGSTKSZ 32768
"""
    lines = content.splitlines(keepends=True)
    inserted = False
    out = []
    for line in lines:
        out.append(line)
        if not inserted and "#include <signal.h>" in line:
            out.append(patch_header)
            inserted = True
    if not inserted:
        out.insert(0, patch_header)
    with open(path, "w", encoding="utf-8") as f:
        f.write("".join(out))
    print("Berhasil menambal SIGSTKSZ pada art/runtime/fault_handler.cc")
PYEOF
fi

# 1. Buat BoardConfig.mk minimal (TARGET_ARCH_VARIANT wajib armv8-a untuk AOSP 11 arm)
cat <<'EOF' > "$DEV_AOSP_DIR/BoardConfig.mk"
TARGET_ARCH := arm
TARGET_ARCH_VARIANT := armv8-a
TARGET_CPU_ABI := armeabi-v7a
TARGET_CPU_ABI2 := armeabi
TARGET_CPU_VARIANT := cortex-a53

TARGET_NO_BOOTLOADER := true
TARGET_NO_KERNEL := false
TARGET_NO_RECOVERY := false

BOARD_KERNEL_PAGESIZE := 2048
BOARD_KERNEL_BASE := 0x80000000
BOARD_KERNEL_TAGS_OFFSET := 0x01e00000
BOARD_RAMDISK_OFFSET := 0x01000000
BOARD_KERNEL_CMDLINE := console=ttyMSM0,115200,n8 androidboot.console=ttyMSM0 androidboot.hardware=qcom msm_rtb.filter=0x237 ehci-hcd.park=3 lpm_levels.sleep_disabled=1 androidboot.bootdevice=7824900.sdhci earlycon=msm_hsl_uart,0x78af000 androidboot.usbconfigfs=true loop.max_part=7

BOARD_SYSTEMIMAGE_PARTITION_SIZE := 2684354560
BOARD_USERDATAIMAGE_PARTITION_SIZE := 10737418240
BOARD_FLASH_BLOCK_SIZE := 131072

TARGET_USERIMAGES_USE_EXT4 := true
BOARD_BUILD_SYSTEM_ROOT_IMAGE := true
BOARD_VNDK_VERSION := current
EOF

# 2. Buat device.mk minimal khusus AOSP tanpa dependensi Lineage/QTI eksternal
cat <<'EOF' > "$DEV_AOSP_DIR/device.mk"
$(call inherit-product-if-exists, vendor/xiaomi/ugglite_aosp/ugglite_aosp-vendor.mk)
$(call inherit-product-if-exists, vendor/jo92os/jo92os.mk)

PRODUCT_USE_DYNAMIC_PARTITIONS := false
TARGET_ENFORCE_RRO := false

PRODUCT_PACKAGES += \
    libGLES_android \
    gralloc.default \
    hwcomposer.default \
    lights.default \
    power.default \
    vibrator.default \
    local_time.default \
    memtrack.default

PRODUCT_PROPERTY_OVERRIDES += \
    ro.hardware=qcom \
    ro.board.platform=msm8937 \
    debug.sf.latch_unsignaled=1
EOF

# 3. Buat produk AOSP murni aosp_ugglite_aosp.mk & AndroidProducts.mk
cat <<'EOF' > "$DEV_AOSP_DIR/aosp_ugglite_aosp.mk"
$(call inherit-product, $(SRC_TARGET_DIR)/product/core_minimal.mk)
$(call inherit-product, device/xiaomi/ugglite_aosp/device.mk)

PRODUCT_NAME := aosp_ugglite_aosp
PRODUCT_DEVICE := ugglite_aosp
PRODUCT_BRAND := Xiaomi
PRODUCT_MANUFACTURER := Xiaomi
PRODUCT_MODEL := Redmi Note 5A Lite
PRODUCT_GMS_CLIENTID_BASE := android-xiaomi

TARGET_SUPPORTS_64_BIT_APPS := false
EOF

cat <<'EOF' > "$DEV_AOSP_DIR/AndroidProducts.mk"
PRODUCT_MAKEFILES := \
    $(LOCAL_DIR)/aosp_ugglite_aosp.mk

COMMON_LUNCH_CHOICES := \
    aosp_ugglite_aosp-user \
    aosp_ugglite_aosp-userdebug \
    aosp_ugglite_aosp-eng
EOF

# 4. Buat kerangka vendor minimal untuk ugglite_aosp
cat <<'EOF' > "$VEND_AOSP_DIR/Android.mk"
LOCAL_PATH := $(call my-dir)

ifeq ($(TARGET_DEVICE),ugglite_aosp)
include $(call all-subdir-makefiles,$(LOCAL_PATH))
endif
EOF

cat <<'EOF' > "$VEND_AOSP_DIR/ugglite_aosp-vendor.mk"
PRODUCT_SOONG_NAMESPACES += vendor/xiaomi/ugglite_aosp
EOF

# 5. Salin bootanimation.zip jika tersedia di overlay/JO92OS/
if [ -f "$OVERLAY_DIR/bootanimation.zip" ]; then
  mkdir -p "$JO92OS_DIR/prebuilt/media"
  cp "$OVERLAY_DIR/bootanimation.zip" "$JO92OS_DIR/prebuilt/media/bootanimation.zip"
fi

# 6. Buat makefile JO92OS untuk properti & optimasi low-RAM ugglite (RAM 2GB)
cat <<'EOF' > "$JO92OS_DIR/jo92os.mk"
PRODUCT_SYSTEM_PROPERTIES += \
    ro.jo92os.version=1.0-A11-aosp \
    ro.jo92os.codename=JO92OS \
    ro.build.display.id=JO92OS-11-ugglite-aosp \
    ro.config.low_ram=true \
    dalvik.vm.heapstartsize=8m \
    dalvik.vm.heapgrowthlimit=128m \
    dalvik.vm.heapsize=256m

ifneq ($(wildcard vendor/jo92os/prebuilt/media/bootanimation.zip),)
PRODUCT_COPY_FILES += \
    vendor/jo92os/prebuilt/media/bootanimation.zip:system/media/bootanimation.zip
endif
EOF

echo "Kernel dir status: $( [ -d "$KERNEL_DIR" ] && echo 'ada' || echo 'tidak ada' )"
echo "=== Selesai membuat kerangka AOSP minimal JO92OS ==="
