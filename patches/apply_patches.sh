#!/usr/bin/env bash
set -euo pipefail

AOSP_DIR="${1:?Path AOSP wajib diisi}"
OVERLAY_DIR="${2:?Path overlay wajib diisi}"

echo "=== Menerapkan kustomisasi JO92OS ==="

DEV_DIR="$AOSP_DIR/device/xiaomi/Mi8937"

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
EOF

  cat <<'EOF' > "$DEV_DIR/AndroidProducts.mk"
PRODUCT_MAKEFILES := \
    $(LOCAL_DIR)/aosp_Mi8937.mk

COMMON_LUNCH_CHOICES := \
    aosp_Mi8937-user \
    aosp_Mi8937-userdebug \
    aosp_Mi8937-eng
EOF

  echo "=== Isi AndroidProducts.mk ==="
  cat "$DEV_DIR/AndroidProducts.mk"
else
  echo "PERINGATAN: Folder $DEV_DIR tidak ditemukan!"
  exit 1
fi

if [ -f "$OVERLAY_DIR/bootanimation.zip" ]; then
  mkdir -p "$AOSP_DIR/vendor/jo92os/prebuilt/media"
  cp "$OVERLAY_DIR/bootanimation.zip" "$AOSP_DIR/vendor/jo92os/prebuilt/media/bootanimation.zip"
  echo "bootanimation.zip JO92OS disalin."
fi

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

for dev_mk in \
  "$AOSP_DIR/device/xiaomi/ugglite/device.mk" \
  "$AOSP_DIR/device/xiaomi/Mi8937/ugglite.mk" \
  "$AOSP_DIR/device/xiaomi/Mi8937/device.mk"
do
  if [ -f "$dev_mk" ]; then
    if ! grep -q "vendor/jo92os/jo92os.mk" "$dev_mk"; then
      echo "" >> "$dev_mk"
      echo '$(call inherit-product-if-exists, vendor/jo92os/jo92os.mk)' >> "$dev_mk"
      echo "Ditambahkan ke: $dev_mk"
    fi
  fi
done

echo "=== Selesai menerapkan patch JO92OS ==="
