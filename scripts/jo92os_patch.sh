#!/usr/bin/env bash
set -euo pipefail

ROM_VERSION="${ROM_VERSION:-1.0-A9-mod}"
OVERLAY_DIR="${GITHUB_WORKSPACE:-$(pwd)}/overlay/JO92OS"
EXT_DIR="$HOME/aex/extracted"
MNT_DIR="$HOME/aex/mnt"
OUT_DIR="$HOME/aex/out"
STAGING="$OUT_DIR/jo92os_staging_system"

mkdir -p "$STAGING/system/media" "$STAGING/media" "$OUT_DIR/bootlogo"

# 1. Bootlogo jika tersedia di overlay/JO92OS, atau cadangan dari paket AEX
if [ -f "$OVERLAY_DIR/logo.img" ]; then
  cp "$OVERLAY_DIR/logo.img" "$OUT_DIR/bootlogo/logo.img"
  echo "Bootlogo JO92OS disiapkan dari overlay/JO92OS/logo.img."
elif [ -f "$OVERLAY_DIR/bootlogo.img" ]; then
  cp "$OVERLAY_DIR/bootlogo.img" "$OUT_DIR/bootlogo/logo.img"
  echo "Bootlogo JO92OS disiapkan dari overlay/JO92OS/bootlogo.img."
else
  BOOTLOGO_AEX=$(find "$EXT_DIR" -maxdepth 2 \( -name "logo.bin" -o -name "logo.img" \) 2>/dev/null | head -n 1 || true)
  if [ -n "$BOOTLOGO_AEX" ]; then
    cp "$BOOTLOGO_AEX" "$OUT_DIR/bootlogo/logo.img"
    echo "Bootlogo AEX asli disalin ke out/bootlogo/logo.img."
  else
    echo "Belum ada logo.img di overlay/JO92OS."
  fi
fi

# 2. Properti identitas JO92OS dan optimasi RAM 2GB ugglite
cat <<EOF > "$STAGING/jo92os.prop"

# === JO92OS Mod (AEX Base - ugglite) ===
ro.jo92os.version=$ROM_VERSION
ro.jo92os.codename=JO92OS
ro.build.display.id=JO92OS-$ROM_VERSION-AEX
ro.config.low_ram=true
dalvik.vm.heapstartsize=8m
dalvik.vm.heapgrowthlimit=128m
dalvik.vm.heapsize=256m
EOF

# 3. Bootanimation jika tersedia di overlay/JO92OS/bootanimation.zip
if [ -f "$OVERLAY_DIR/bootanimation.zip" ]; then
  cp "$OVERLAY_DIR/bootanimation.zip" "$STAGING/system/media/bootanimation.zip"
  cp "$OVERLAY_DIR/bootanimation.zip" "$STAGING/media/bootanimation.zip"
  echo "Bootanimation JO92OS disalin."
else
  echo "Belum ada bootanimation.zip di overlay/JO92OS."
fi

# 4. Bongkar system.new.dat.br dan suntik perubahan ke system.img
DAT_BR=$(find "$EXT_DIR" -maxdepth 3 -name "system.new.dat.br" 2>/dev/null | head -n 1 || true)
TRANS_LIST=$(find "$EXT_DIR" -maxdepth 3 -name "system.transfer.list" 2>/dev/null | head -n 1 || true)

if [ -n "$DAT_BR" ] && [ -n "$TRANS_LIST" ]; then
  echo "Mengekstrak system.new.dat.br..."
  brotli -d "$DAT_BR" -o "$HOME/aex/system.new.dat"

  echo "Mengonversi system.new.dat ke system.img..."
  python3 "$HOME/tools/bin/sdat2img.py" "$TRANS_LIST" "$HOME/aex/system.new.dat" "$HOME/aex/system.img"

  echo "Mounting system.img..."
  sudo mount -o loop "$HOME/aex/system.img" "$MNT_DIR"

  for bp in "$MNT_DIR/system/build.prop" "$MNT_DIR/build.prop"; do
    if [ -f "$bp" ]; then
      cat "$STAGING/jo92os.prop" | sudo tee -a "$bp" >/dev/null
    fi
  done

  if [ -f "$STAGING/system/media/bootanimation.zip" ]; then
    sudo mkdir -p "$MNT_DIR/system/media"
    sudo cp "$STAGING/system/media/bootanimation.zip" "$MNT_DIR/system/media/bootanimation.zip"
    if [ -d "$MNT_DIR/media" ]; then
      sudo cp "$STAGING/system/media/bootanimation.zip" "$MNT_DIR/media/bootanimation.zip"
    fi
  fi

  if [ -d "$OVERLAY_DIR/extra" ]; then
    sudo cp -r "$OVERLAY_DIR/extra/." "$MNT_DIR/"
  fi

  sudo umount "$MNT_DIR"
  echo "system.img berhasil disuntik JO92OS."
else
  echo "system.new.dat.br atau system.transfer.list tidak ditemukan."
  exit 1
fi

# 5. Kemas ulang zip hasil modifikasi
echo "Mengemas ulang zip JO92OS..."
rm -f "$EXT_DIR/system.new.dat.br" "$EXT_DIR/system.new.dat" "$EXT_DIR/system.patch.dat"
img2simg "$HOME/aex/system.img" "$EXT_DIR/system.img"

(
  cd "$EXT_DIR"
  zip -rq "$OUT_DIR/JO92OS-ugglite-AEX-mod.zip" .
)

ls -lh "$OUT_DIR/JO92OS-ugglite-AEX-mod.zip"
