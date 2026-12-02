#!/usr/bin/env bash
set -euo pipefail

AOSP_DIR="${1:?Path AOSP wajib diisi}"
OVERLAY_DIR="${2:?Path overlay wajib diisi}"

echo "=== Menerapkan kustomisasi & perbaikan tree JO92OS ==="

DEV_DIR="$AOSP_DIR/device/xiaomi/Mi8937"
COMMON_DIR="$AOSP_DIR/device/xiaomi/mithorium-common"
KERNEL_DIR="$AOSP_DIR/kernel/xiaomi/mithorium-4.9"

# 1. Init submodule kernel jika ada
if [ -d "$KERNEL_DIR/.git" ]; then
  echo "Mengecek submodule kernel di $KERNEL_DIR..."
  git -C "$KERNEL_DIR" submodule update --init --recursive --depth=1 || true
fi

# 2. Komentari baris terkait KernelSU dan sepolicy-legacy-um_mithorium
if [ -f "$COMMON_DIR/BoardConfigCommon.mk" ]; then
  if [ ! -f "$KERNEL_DIR/kernel/techpack/KernelSU/kernel/ksu.c" ]; then
    echo "KernelSU tidak ditemukan, mengomentari baris KernelSU di BoardConfigCommon.mk..."
    sed -i '/KernelSU/s/^/# /' "$COMMON_DIR/BoardConfigCommon.mk"
  fi
  echo "Menyesuaikan baris sepolicy-legacy-um_mithorium di BoardConfigCommon.mk..."
  sed -i '/sepolicy-legacy-um_mithorium/s/^/# /' "$COMMON_DIR/BoardConfigCommon.mk"
fi

# 3. Rapikan endif yatim / tidak seimbang di BoardConfigCommon.mk
if [ -f "$COMMON_DIR/BoardConfigCommon.mk" ]; then
  echo "Memeriksa keseimbangan blok kondisional di BoardConfigCommon.mk..."
  python3 - "$COMMON_DIR/BoardConfigCommon.mk" <<'PYEOF'
import sys, re

path = sys.argv[1]
with open(path, "r", encoding="utf-8", errors="replace") as f:
    lines = f.readlines()

open_re = re.compile(r'^\s*(ifeq|ifneq|ifdef|ifndef)\b')
endif_re = re.compile(r'^\s*endif\b')

depth = 0
out = []
removed = []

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
            removed.append((idx, line.rstrip("\n")))
            out.append(f"# [JO92OS removed orphan endif at line {idx}] {line}")
    else:
        out.append(line)

while depth > 0:
    depth -= 1
    out.append("endif\n")

with open(path, "w", encoding="utf-8") as f:
    f.writelines(out)

print("Orphan endif dikomentari:", removed)
PYEOF

  # 4. Tangani baris error 'Argument missing' di sekitar baris 235 pada BoardConfigCommon.mk
  python3 - "$COMMON_DIR/BoardConfigCommon.mk" <<'PYEOF'
import sys

path = sys.argv[1]
with open(path, "r", encoding="utf-8", errors="replace") as f:
    lines = f.readlines()

start = max(0, 225)
end = min(len(lines), 245)
print("=== Isi baris 226-245 BoardConfigCommon.mk sebelum perbaikan argumen ===")
for i in range(start, end):
    print(f"{i+1}: {lines[i]}", end="")

# Komentari baris 230-240 jika masih ada baris aktif yang memicu 'Argument missing'
for i in range(max(0, 229), min(len(lines), 240)):
    s = lines[i].lstrip()
    if s and not s.startswith("#") and not s.startswith(("ifeq", "ifneq", "ifdef", "ifndef", "else", "endif")):
        if "$(" in s or "include" in s or "BOARD_" in s or "TARGET_" in s:
            lines[i] = f"# [JO92OS] {lines[i]}"

with open(path, "w", encoding="utf-8") as f:
    f.writelines(f.writelines(lines) if False else lines)
PYEOF
fi

# 5. Buat produk AOSP murni aosp_Mi8937.mk & daftarkan ke AndroidProducts.mk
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
  echo "Produk aosp_Mi8937 berhasil dikonfigurasi."
else
  echo "ERROR: Folder $DEV_DIR tidak ditemukan!"
  exit 1
fi

# 6. Salin bootanimation.zip jika tersedia di overlay/JO92OS/
if [ -f "$OVERLAY_DIR/bootanimation.zip" ]; then
  mkdir -p "$AOSP_DIR/vendor/jo92os/prebuilt/media"
  cp "$OVERLAY_DIR/bootanimation.zip" "$AOSP_DIR/vendor/jo92os/prebuilt/media/bootanimation.zip"
  echo "bootanimation.zip JO92OS disalin."
fi

# 7. Buat makefile JO92OS untuk properti & optimasi low-RAM ugglite (RAM 2GB)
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

# 8. Sertakan jo92os.mk di akhir device.mk Mi8937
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
