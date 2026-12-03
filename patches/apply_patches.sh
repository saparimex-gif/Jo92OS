#!/usr/bin/env bash
set -euo pipefail

AOSP_DIR="${1:?Path AOSP wajib diisi}"
OVERLAY_DIR="${2:?Path overlay wajib diisi}"

echo "=== Menerapkan kustomisasi & perbaikan tree JO92OS ==="

DEV_DIR="$AOSP_DIR/device/xiaomi/Mi8937"
CAM_DIR="$AOSP_DIR/device/xiaomi/mi8937-camera"
COMMON_DIR="$AOSP_DIR/device/xiaomi/mithorium-common"
VEND_DEV_DIR="$AOSP_DIR/vendor/xiaomi/Mi8937"
VEND_COMMON_DIR="$AOSP_DIR/vendor/xiaomi/mithorium-common"
GPS_HW_DIR="$AOSP_DIR/hardware/qcom/gps"
PRIMA_MK="$AOSP_DIR/vendor/qcom/opensource/wlan/prima/Android.mk"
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

# 3. Komentari blok math_lt PRODUCT_SHIPPING_API_LEVEL yang bikin Argument missing di AOSP 11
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

  # 4. Rapikan sisa endif yatim / tidak seimbang setelah blok dikomentari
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
fi

# 5. Perbaiki pemanggilan AndroidKernelModule.mk yang hilang di wlan/prima/Android.mk
if [ -f "$PRIMA_MK" ] && [ ! -f "$AOSP_DIR/device/qcom/common/dlkm/AndroidKernelModule.mk" ]; then
  echo "Mengomentari referensi AndroidKernelModule.mk di $PRIMA_MK..."
  python3 - "$PRIMA_MK" <<'PYEOF'
import sys

path = sys.argv[1]
with open(path, "r", encoding="utf-8", errors="replace") as f:
    lines = f.readlines()

out = []
for line in lines:
    if "AndroidKernelModule.mk" in line and not line.lstrip().startswith("#"):
        out.append(f"# [JO92OS] {line}")
    else:
        out.append(line)

with open(path, "w", encoding="utf-8") as f:
    f.writelines(out)
PYEOF
fi

# 6. Cegah bentrok modul GPS (libloc_core) antara hardware/qcom/gps dan mithorium-common/gps
if [ -d "$GPS_HW_DIR" ]; then
  echo "Menonaktifkan seluruh Android.mk di $GPS_HW_DIR agar tidak bentrok dengan mithorium-common/gps..."
  find "$GPS_HW_DIR" -name "Android.mk" -exec sh -c 'printf "# Disabled by JO92OS\n" > "$1"' _ {} \;
fi

# 7. Bersihkan referensi libgui_vendor pada Android.mk di mithorium-common
if [ -d "$COMMON_DIR" ]; then
  python3 - "$COMMON_DIR" <<'PYEOF'
import os, sys

root = sys.argv[1]
patched = []
for dirpath, _, filenames in os.walk(root):
    for fn in filenames:
        if not fn.endswith(".mk"):
            continue
        fp = os.path.join(dirpath, fn)
        try:
            with open(fp, "r", encoding="utf-8", errors="replace") as f:
                lines = f.readlines()
        except OSError:
            continue
        if not any("libgui_vendor" in l for l in lines):
            continue
        new_lines = []
        for l in lines:
            if "libgui_vendor" in l and not l.lstrip().startswith("#"):
                new_lines.append(f"# [JO92OS] {l}")
            else:
                new_lines.append(l)
        with open(fp, "w", encoding="utf-8") as f:
            f.writelines(new_lines)
        patched.append(fp)
if patched:
    print("Referensi libgui_vendor dikomentari di:", patched)
PYEOF
fi

# 8. Perbaiki C_INCLUDES yang diawali '/' langsung pada mi8937-camera
if [ -d "$CAM_DIR" ]; then
  echo "Memperbaiki path C_INCLUDES ilegal di $CAM_DIR..."
  python3 - "$CAM_DIR" <<'PYEOF'
import os, re, sys

root = sys.argv[1]
bad_tokens = [
    "/libstagefrighthw",
    "/mm-core/inc",
    "/libqservice",
]
patched = []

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
            patched.append(fp)

print("File camera .mk diperbaiki:", patched)
PYEOF
fi

# 9. Bersihkan dependensi modul Lineage di Android.bp
for bp_file in \
  "$COMMON_DIR/parts/Android.bp" \
  "$COMMON_DIR/libshim/Android.bp" \
  "$DEV_DIR/touch/Android.bp"
do
  if [ -f "$bp_file" ]; then
    echo "Membersihkan dependensi undefined module di $bp_file..."
    python3 - "$bp_file" <<'PYEOF'
import sys, re

path = sys.argv[1]
with open(path, "r", encoding="utf-8", errors="replace") as f:
    content = f.read()

undef_mods = [
    r'org\.lineageos\.settings\.resources',
    r'libgui_vendor',
    r'vendor\.lineage\.touch@1\.0',
    r'telephony-ext',
]

for mod in undef_mods:
    content = re.sub(r'\s*"' + mod + r'",?', '', content)

with open(path, "w", encoding="utf-8") as f:
    f.write(content)
PYEOF
  fi
done

# 10. Bersihkan referensi telephony-ext di file .mk dan .bp pada device & vendor Mi8937/mithorium
for target_dir in "$DEV_DIR" "$COMMON_DIR" "$VEND_DEV_DIR" "$VEND_COMMON_DIR"; do
  if [ -d "$target_dir" ]; then
    python3 - "$target_dir" <<'PYEOF'
import os, re, sys

root = sys.argv[1]
patched = []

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
                    cleaned = re.sub(r'\s*"?telephony-ext"?,?', '', line)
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
            patched.append(fp)

if patched:
    print("Referensi telephony-ext dibersihkan di:", patched)
PYEOF
  fi
done

# 11. Tambahkan rule build kernel ke $(PRODUCT_OUT)/kernel agar boot.img tidak gagal
if [ -d "$DEV_DIR" ] && [ -d "$KERNEL_DIR" ]; then
  echo "Menambahkan rule kompilasi kernel untuk $(PRODUCT_OUT)/kernel..."
  cat <<'EOF' > "$DEV_DIR/kernel_build.mk"
ifeq ($(TARGET_PREBUILT_KERNEL),)
JO92OS_KERNEL_SRC := kernel/xiaomi/mithorium-4.9
JO92OS_KERNEL_OUT := $(TARGET_OUT_INTERMEDIATES)/KERNEL_OBJ
JO92OS_KERNEL_BIN := $(PRODUCT_OUT)/kernel

JO92OS_GCC_DIR := $(abspath prebuilts/gcc/linux-x86/aarch64/aarch64-linux-android-4.9/bin)
JO92OS_CLANG_DIR := $(abspath prebuilts/clang/host/linux-x86)

$(JO92OS_KERNEL_BIN):
	@echo "=== [JO92OS] Mengompilasi kernel mithorium-4.9 ==="
	@mkdir -p $(JO92OS_KERNEL_OUT) $(dir $@)
	@DEFCONF=$$(ls $(JO92OS_KERNEL_SRC)/arch/arm64/configs/*ugglite* $(JO92OS_KERNEL_SRC)/arch/arm64/configs/*mithorium* $(JO92OS_KERNEL_SRC)/arch/arm64/configs/*msm8937* 2>/dev/null | head -n 1); \
	if [ -z "$$DEFCONF" ]; then \
		DEFCONF=$$(ls $(JO92OS_KERNEL_SRC)/arch/arm64/configs/*_defconfig 2>/dev/null | head -n 1); \
	fi; \
	DEFNAME=$$(basename "$$DEFCONF"); \
	echo "Menggunakan defconfig: $$DEFNAME"; \
	CLANG_BIN=$$(find $(JO92OS_CLANG_DIR) -maxdepth 3 -name "clang" -type f 2>/dev/null | head -n 1); \
	if [ -n "$$CLANG_BIN" ] && [ -d "$(JO92OS_GCC_DIR)" ]; then \
		CLANG_TRIPLE=aarch64-linux-gnu- CROSS_COMPILE="$(JO92OS_GCC_DIR)/aarch64-linux-android-" \
		$(MAKE) -C $(JO92OS_KERNEL_SRC) O=$(abspath $(JO92OS_KERNEL_OUT)) ARCH=arm64 CC="$$CLANG_BIN" "$$DEFNAME"; \
		CLANG_TRIPLE=aarch64-linux-gnu- CROSS_COMPILE="$(JO92OS_GCC_DIR)/aarch64-linux-android-" \
		$(MAKE) -C $(JO92OS_KERNEL_SRC) O=$(abspath $(JO92OS_KERNEL_OUT)) ARCH=arm64 CC="$$CLANG_BIN" -j$$(nproc --all); \
	elif [ -d "$(JO92OS_GCC_DIR)" ]; then \
		CROSS_COMPILE="$(JO92OS_GCC_DIR)/aarch64-linux-android-" \
		$(MAKE) -C $(JO92OS_KERNEL_SRC) O=$(abspath $(JO92OS_KERNEL_OUT)) ARCH=arm64 "$$DEFNAME"; \
		CROSS_COMPILE="$(JO92OS_GCC_DIR)/aarch64-linux-android-" \
		$(MAKE) -C $(JO92OS_KERNEL_SRC) O=$(abspath $(JO92OS_KERNEL_OUT)) ARCH=arm64 -j$$(nproc --all); \
	else \
		$(MAKE) -C $(JO92OS_KERNEL_SRC) O=$(abspath $(JO92OS_KERNEL_OUT)) ARCH=arm64 "$$DEFNAME"; \
		$(MAKE) -C $(JO92OS_KERNEL_SRC) O=$(abspath $(JO92OS_KERNEL_OUT)) ARCH=arm64 -j$$(nproc --all); \
	fi; \
	for img in \
		"$(JO92OS_KERNEL_OUT)/arch/arm64/boot/Image.gz-dtb" \
		"$(JO92OS_KERNEL_OUT)/arch/arm64/boot/Image.dtb" \
		"$(JO92OS_KERNEL_OUT)/arch/arm64/boot/Image.gz" \
		"$(JO92OS_KERNEL_OUT)/arch/arm64/boot/Image"; do \
		if [ -f "$$img" ]; then \
			cp "$$img" "$@"; \
			echo "Kernel tersalin ke $@ dari $$img"; \
			break; \
		fi; \
	done
endif
EOF

  # Buat stub kosong rootdir/kernel_build.mk dan komentari include lama yang mengarah ke rootdir/kernel_build.mk
  mkdir -p "$DEV_DIR/rootdir"
  printf "# Stub by JO92OS\n" > "$DEV_DIR/rootdir/kernel_build.mk"

  if [ -f "$DEV_DIR/Android.mk" ]; then
    python3 - "$DEV_DIR/Android.mk" <<'PYEOF'
import sys

path = sys.argv[1]
with open(path, "r", encoding="utf-8", errors="replace") as f:
    lines = f.readlines()

out = []
for line in lines:
    if "rootdir/kernel_build.mk" in line and not line.lstrip().startswith("#"):
        out.append(f"# [JO92OS] {line}")
    else:
        out.append(line)

with open(path, "w", encoding="utf-8") as f:
    f.writelines(out)
PYEOF
    if ! grep -q "include \$(LOCAL_PATH)/kernel_build.mk" "$DEV_DIR/Android.mk"; then
      echo "" >> "$DEV_DIR/Android.mk"
      echo 'include $(LOCAL_PATH)/kernel_build.mk' >> "$DEV_DIR/Android.mk"
    fi
  else
    cat <<'EOF' > "$DEV_DIR/Android.mk"
LOCAL_PATH := $(call my-dir)
include $(LOCAL_PATH)/kernel_build.mk
EOF
  fi
fi

# 12. Buat produk AOSP murni aosp_Mi8937.mk & daftarkan ke AndroidProducts.mk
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
  echo "Produk aosp_Mi8937 berhasil dikonfigurasi (32-bit apps / low-RAM)."
else
  echo "ERROR: Folder $DEV_DIR tidak ditemukan!"
  exit 1
fi

# 13. Salin bootanimation.zip jika tersedia di overlay/JO92OS/
if [ -f "$OVERLAY_DIR/bootanimation.zip" ]; then
  mkdir -p "$AOSP_DIR/vendor/jo92os/prebuilt/media"
  cp "$OVERLAY_DIR/bootanimation.zip" "$AOSP_DIR/vendor/jo92os/prebuilt/media/bootanimation.zip"
  echo "bootanimation.zip JO92OS disalin."
fi

# 14. Buat makefile JO92OS untuk properti & optimasi low-RAM ugglite (RAM 2GB)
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

# 15. Sertakan jo92os.mk di akhir device.mk Mi8937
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
