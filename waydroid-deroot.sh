#!/usr/bin/env bash
# ============================================================================
#  waydroid-deroot — снятие рута и починка проверок Standoff 2 в Waydroid
#  Все изменения обратимы: перед правкой делаются бэкапы в $W/deroot-backup.
#  Запуск: sudo bash waydroid-deroot.sh <команда>   (см. GUIDE.md)
# ============================================================================
set -uo pipefail

W=/var/lib/waydroid
BASE=$W/waydroid_base.prop
LIVE=$W/waydroid.prop
OBP=$W/overlay/system/build.prop
IMG=$W/images/system.img
OVL=$W/overlay/system
DATA=/home/noort/.local/share/waydroid/data
BK=$W/deroot-backup
MODE=${1:-help}
TS=$(date +%Y%m%d-%H%M%S)

HOU_URL=https://github.com/supremegamers/vendor_intel_proprietary_houdini/archive/2f8f088671182e17e67321e098e8411a3972a628.zip
HOU_MD5=37fe0899f1e4da7f9a724cca1c1ab1ea

FP=google/redfin/redfin:13/TQ3A.230805.001/10316531:user/release-keys
DESC="redfin-user 13 TQ3A.230805.001 10316531 release-keys"
KEYS="ro.build.type ro.build.tags ro.debuggable ro.secure ro.adb.secure ro.build.id ro.build.flavor ro.build.fingerprint ro.system.build.fingerprint ro.system.build.id ro.system.build.type ro.system.build.tags ro.system.build.product ro.system.build.flavor ro.system.build.description ro.build.description ro.build.display.id ro.bootimage.build.fingerprint ro.product.build.fingerprint ro.vendor.build.fingerprint ro.vendor.build.type ro.vendor.build.tags ro.vendor.build.id ro.product.brand ro.product.manufacturer ro.product.name ro.product.device ro.product.model ro.product.board ro.build.version.security_patch ro.build.version.incremental ro.build.date ro.build.date.utc ro.build.user ro.build.host ro.boot.verifiedbootstate ro.boot.flash.locked ro.boot.veritymode ro.boot.vbmeta.device_state ro.warranty_bit ro.boot.warranty_bit ro.kernel.qemu ro.dalvik.vm.native.bridge"

# --- служебное ---------------------------------------------------------------
need_root() { [ "$(id -u)" -eq 0 ] || { echo "ОШИБКА: запускай через sudo" >&2; exit 1; }; }

bridge_lib() {  # какой движок трансляции реально установлен
  if [ -f "$OVL/lib64/libhoudini.so" ]; then echo "libhoudini.so"; else echo "libndk_translation.so"; fi
}

android() {  # команда внутри Android (нужен root)
  lxc-attach -P "$W/lxc" -n waydroid -- /system/bin/sh -c "$1" 2>/dev/null \
    || waydroid shell -- /system/bin/sh -c "$1"
}

# --- блок целевых пропсов ----------------------------------------------------
block() {
  local bridge; bridge=$(bridge_lib)
cat <<EOF
ro.build.type=user
ro.build.tags=release-keys
ro.debuggable=0
ro.secure=1
ro.adb.secure=1
ro.build.id=TQ3A.230805.001
ro.build.flavor=redfin-user
ro.build.fingerprint=$FP
ro.build.description=$DESC
ro.build.display.id=$FP
ro.system.build.fingerprint=$FP
ro.system.build.id=TQ3A.230805.001
ro.system.build.type=user
ro.system.build.tags=release-keys
ro.system.build.product=redfin
ro.system.build.flavor=redfin-user
ro.system.build.description=$DESC
ro.bootimage.build.fingerprint=$FP
ro.product.build.fingerprint=$FP
ro.vendor.build.fingerprint=$FP
ro.vendor.build.id=TQ3A.230805.001
ro.vendor.build.type=user
ro.vendor.build.tags=release-keys
ro.product.brand=google
ro.product.manufacturer=Google
ro.product.name=redfin
ro.product.device=redfin
ro.product.model=Pixel 5
ro.product.board=redfin
ro.build.version.security_patch=2023-08-05
ro.build.version.incremental=10316531
ro.build.date=Tue Aug  8 02:14:52 UTC 2023
ro.build.date.utc=1691460892
ro.build.user=android-build
ro.build.host=abfarm
ro.boot.verifiedbootstate=green
ro.boot.flash.locked=1
ro.boot.veritymode=enforcing
ro.boot.vbmeta.device_state=locked
ro.warranty_bit=0
ro.boot.warranty_bit=0
ro.kernel.qemu=0
ro.dalvik.vm.native.bridge=$bridge
EOF
}

# --- команды ----------------------------------------------------------------
cmd_check() {
  need_root
  echo "=== 1. Рут: su / magisk / пакеты"
  android 'command -v su || echo "su: не найден"'; 
  android 'ls -d /system/etc/init/magisk /sbin/su /product/bin/su /data/adb/magisk /data/adb/modules 2>/dev/null || echo "magisk-путей нет"'
  android 'ps -A 2>/dev/null | grep -iE "magisk|busybox" | head -3 || echo "процессов magisk нет"'
  echo "=== 2. Пропсы"
  for p in ro.build.tags ro.build.type ro.debuggable ro.build.fingerprint ro.product.model ro.boot.verifiedbootstate ro.dalvik.vm.native.bridge; do
    printf "  %-32s %s\n" "$p" "$(android "getprop $p")"
  done
  echo "=== 3. Движок трансляции"
  printf "  файл в оверлее: %s\n" "$(bridge_lib)"
  android 'ls -l /system/bin/houdini /system/bin/houdini64 2>/dev/null | head -2'
  echo "=== 4. SELinux (в Waydroid всегда Disabled — не лечится)"
  printf "  getenforce: %s\n" "$(android getenforce)"
  echo "=== 5. Бэкапы"
  ls -1 "$BK" 2>/dev/null | head -8 || echo "  бэкапов пока нет"
}

cmd_cleanup() {
  need_root
  local d=$BK/$TS f
  mkdir -p "$d"
  for f in \
    "$OVL/etc/init/resetprop.rc" \
    "$OVL/etc/resetprop" \
    "$OVL/etc/resetprop.sh" \
    "$OVL/etc/init/hw/init.zygote32.rc" \
    "$OVL/etc/init/hw/init.zygote64_32.rc" \
    "$OVL/etc/init/magisk" \
    "$DATA/adb/magisk" \
    "$DATA/adb/modules"; do
    if [ -e "$f" ]; then mv "$f" "$d"/ 2>/dev/null && echo "  вынесено: $f"; fi
  done
  rmdir "$OVL/etc/init/hw" 2>/dev/null && echo "  удалён пустой hw/"
  echo "  каталог бэкапа: $d"
}

cmd_props() {
  need_root
  local f tmp
  mkdir -p "$BK" "$OVL"
  for f in "$BASE" "$LIVE"; do
    [ -f "$f" ] || { echo "ОШИБКА: нет $f" >&2; exit 1; }
    cp -a "$f" "$BK/$(basename "$f").pre-$TS"
    tmp=$(mktemp)
    grep -v -E "^($(echo "$KEYS" | tr " " "|"))=" "$f" > "$tmp" || true
    cat "$tmp" > "$f"; rm -f "$tmp"
    block >> "$f"; chmod 644 "$f"
    echo "  пропсы: $f"
  done
  if debugfs -R "cat /system/build.prop" "$IMG" 2>/dev/null > "$BK/build.prop.orig-$TS" && [ -s "$BK/build.prop.orig-$TS" ]; then
    [ -f "$OBP" ] && cp -a "$OBP" "$BK/build.prop.overlay-prev-$TS"
    cp "$BK/build.prop.orig-$TS" "$OBP.tmp"
    while IFS= read -r kv; do
      k=${kv%%=*}; v=${kv#*=}
      if grep -q "^$k=" "$OBP.tmp"; then sed -i "s|^$k=.*|$k=$v|" "$OBP.tmp";
      else printf "%s=%s\n" "$k" "$v" >> "$OBP.tmp"; fi
    done < <(block)
    mv "$OBP.tmp" "$OBP"; chmod 644 "$OBP"; chown root:root "$OBP" 2>/dev/null || true
    echo "  пропсы: $OBP ($(wc -l < "$OBP") строк)"
  else
    echo "  ВНИМАНИЕ: не смог прочитать build.prop из образа, правил только waydroid*.prop" >&2
  fi
  echo "  Готово. Перезапуск: sudo waydroid container restart"
}

cmd_houdini() {
  need_root
  local tmp=/tmp/wd-houdini.$$ root
  echo "  [1/5] бэкап оверлея"
  mkdir -p "$BK"
  tar czf "$BK/overlay-$TS.tar.gz" -C "$W" overlay 2>/dev/null && echo "        $BK/overlay-$TS.tar.gz"
  echo "  [2/5] загрузка libhoudini (Android 13)"
  curl -fsSL --max-time 300 -o "$tmp.zip" "$HOU_URL" || { echo "ОШИБКА: не скачалось" >&2; exit 1; }
  [ "$(md5sum "$tmp.zip" | cut -d" " -f1)" = "$HOU_MD5" ] || { echo "ОШИБКА: md5 не совпал" >&2; exit 1; }
  rm -rf "$tmp" && mkdir -p "$tmp"
  unzip -q "$tmp.zip" -d "$tmp" || { echo "ОШИБКА: не распаковалось" >&2; exit 1; }
  root=$(ls -d "$tmp"/*/prebuilts | head -1)
  [ -n "$root" ] || { echo "ОШИБКА: нет prebuilts в архиве" >&2; exit 1; }
  echo "  [3/5] остановка сессии"
  waydroid session stop >/dev/null 2>&1 || true; sleep 2
  echo "  [4/5] замена libndk -> houdini"
  rm -rf "$OVL/bin/arm" "$OVL/bin/arm64" "$OVL/bin/ndk_translation_program_runner_binfmt_misc" \
         "$OVL/bin/ndk_translation_program_runner_binfmt_misc_arm64" "$OVL/lib/arm" "$OVL/lib64/arm64" \
         "$OVL/etc/binfmt_misc" "$OVL/etc/init/ndk_translation.rc" "$OVL/etc/ld.config.arm.txt" \
         "$OVL/etc/ld.config.arm64.txt" 2>/dev/null
  rm -f "$OVL"/lib64/libndk_translation* "$OVL"/lib/libndk_translation* 2>/dev/null
  cp -a "$root/." "$OVL/"
  sed -i -e "s|^ro.dalvik.vm.native.bridge=.*|ro.dalvik.vm.native.bridge=libhoudini.so|" \
         -e "/^ro.ndk_translation.version=/d" "$BASE" "$LIVE" 2>/dev/null
  echo "  [5/5] перезапуск контейнера"
  systemctl restart waydroid-container
  rm -rf "$tmp" "$tmp.zip"
  echo "  Готово. Запусти UI заново: waydroid show-full-ui"
}

cmd_revert() {
  need_root
  local f b n=0
  for f in "$BASE" "$LIVE"; do
    b=$(ls -1t "$BK/$(basename "$f").pre-"* 2>/dev/null | head -1)
    if [ -n "$b" ]; then cp -a "$b" "$f"; echo "  восстановлен $f"; n=1; fi
  done
  b=$(ls -1t "$BK/build.prop.overlay-prev-"* 2>/dev/null | head -1)
  if [ -n "$b" ]; then cp -a "$b" "$OBP"; echo "  восстановлен $OBP"; n=1
  else rm -f "$OBP" && echo "  удалён $OBP"; n=1; fi
  local ov; ov=$(ls -1t "$BK/overlay-"*.tar.gz 2>/dev/null | head -1)
  if [ -n "$ov" ]; then echo "  оверлей в бэкапе: $ov"; echo "  вернуть вручную: tar xzf $ov -C $W"; fi
  [ $n -eq 1 ] || { echo "ОШИБКА: бэкапов не найдено" >&2; exit 1; }
  echo "  Готово. Перезапуск: sudo waydroid container restart"
}

usage() {
  cat <<EOF
waydroid-deroot — снятие рута и починка проверок в Waydroid

  sudo bash $0 check      диагностика: рут, пропсы, движок трансляции
  sudo bash $0 cleanup    вынести остатки Magisk/Kitsune в бэкап
  sudo bash $0 props      привести пропсы к release-keys + Pixel 5 (идемпотентно)
  sudo bash $0 houdini    поставить движок ARM-трансляции libhoudini (лечит зависание на 89%)
  sudo bash $0 revert     откатить пропсы/overlay build.prop из бэкапа

  Бэкапы: $BK
  После props/houdini: sudo waydroid container restart
EOF
}

case "$MODE" in
  check)   cmd_check ;;
  cleanup) cmd_cleanup ;;
  props)   cmd_props ;;
  houdini) cmd_houdini ;;
  revert)  cmd_revert ;;
  *)       usage ;;
esac
