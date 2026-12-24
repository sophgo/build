#!/bin/bash
set -e

if [ -z "$1" ]; then
  echo "usage: $0 rootfs_dir"
  exit 1
fi

ROOTFS_DIR="$1"
DEB_DIR="${TOP_DIR}/sophon_media/buildit"
MEDIA_PREFIX="${ROOTFS_DIR}/opt/sophon"
LIBSOPHON_LIB="/mnt/system/usr/lib/libsophon-0.4.9/lib"
QEMU_AARCH64="$(command -v qemu-aarch64-static || true)"

if [ ! -d "${DEB_DIR}" ]; then
  echo "Error: ${DEB_DIR} not found"
  exit 1
fi

rm -rf "${MEDIA_PREFIX}"
mkdir -p "${MEDIA_PREFIX}" "${ROOTFS_DIR}/etc/ld.so.conf.d" "${ROOTFS_DIR}/etc/profile.d" "${ROOTFS_DIR}/usr/bin"

shopt -s nullglob
runtime_debs=(
  "${DEB_DIR}"/sophon-media-soc-sophon-ffmpeg_*_arm64.deb
  "${DEB_DIR}"/sophon-media-soc-sophon-opencv_*_arm64.deb
  "${DEB_DIR}"/sophon-media-soc-sophon-gstreamer_*_arm64.deb
  "${DEB_DIR}"/sophon-media-soc-sophon-sample_*_arm64.deb
  "${DEB_DIR}"/sophon-media-soc-sophon-weston_*_arm64.deb
  "${DEB_DIR}"/sophon-media-soc-sophon-qt_*_arm64.deb
)
shopt -u nullglob

filtered_debs=()
for deb in "${runtime_debs[@]}"; do
  case "$(basename "${deb}")" in
    *-dev_*) continue ;;
  esac
  filtered_debs+=("${deb}")
done

if [ "${#filtered_debs[@]}" -eq 0 ]; then
  echo "Error: sophon_media runtime debs not found in ${DEB_DIR}"
  exit 1
fi

for deb in "${filtered_debs[@]}"; do
  dpkg-deb -x "${deb}" "${ROOTFS_DIR}"
done

for pkg_dir in "${MEDIA_PREFIX}"/sophon-*_*; do
  [ -d "${pkg_dir}" ] || continue
  pkg_name="$(basename "${pkg_dir}")"
  latest_name="${pkg_name%_*}"
  ln -sfn "${pkg_name}" "${MEDIA_PREFIX}/${latest_name}-latest"
  if [ -d "${pkg_dir}/data" ]; then
    for conf in "${pkg_dir}/data/"*.conf; do
      [ -f "${conf}" ] || continue
      cp -f "${conf}" "${ROOTFS_DIR}/etc/ld.so.conf.d/"
    done
    for autoconf in "${pkg_dir}/data/"*autoconf.sh; do
      [ -f "${autoconf}" ] || continue
      cp -f "${autoconf}" "${ROOTFS_DIR}/etc/profile.d/"
    done
  fi
done

cat > "${ROOTFS_DIR}/etc/profile.d/sophon-media.sh" <<EOF
export PATH="\$PATH:/opt/sophon/sophon-ffmpeg-latest/bin:/opt/sophon/sophon-opencv-latest/bin:/opt/sophon/sophon-gstreamer-latest/bin:/opt/sophon/sophon-sample-latest/bin:/opt/sophon/sophon-weston-latest/bin"
export LD_LIBRARY_PATH="\$LD_LIBRARY_PATH:/opt/sophon/sophon-ffmpeg-latest/lib:/opt/sophon/sophon-opencv-latest/lib:/opt/sophon/sophon-gstreamer-latest/lib:/opt/sophon/sophon-qt-latest/lib:/opt/sophon/sophon-weston-latest/lib:/opt/sophon/sophon-weston-latest/lib/weston:/opt/sophon/sophon-weston-latest/lib/libweston-12:${LIBSOPHON_LIB}"
export GST_PLUGIN_PATH="/opt/sophon/sophon-gstreamer-latest/lib\${GST_PLUGIN_PATH:+:\$GST_PLUGIN_PATH}"
export PKG_CONFIG_PATH="/opt/sophon/sophon-ffmpeg-latest/lib/pkgconfig:/opt/sophon/sophon-opencv-latest/lib/pkgconfig:/opt/sophon/sophon-gstreamer-latest/lib/pkgconfig\${PKG_CONFIG_PATH:+:\$PKG_CONFIG_PATH}"
EOF
chmod 755 "${ROOTFS_DIR}/etc/profile.d/sophon-media.sh"

rm -f "${ROOTFS_DIR}/etc/profile.d/sophon-ffmpeg.sh"
rm -f "${ROOTFS_DIR}/etc/ld.so.conf.d/sophon-ffmpeg.conf"
rm -rf "${ROOTFS_DIR}/mnt/system/usr/lib/sophon-ffmpeg" "${ROOTFS_DIR}/mnt/system/usr/lib"/sophon-ffmpeg-*

write_wrapper() {
  local name="$1"
  local target="$2"
  cat > "${ROOTFS_DIR}/usr/bin/${name}" <<EOF
#!/bin/sh
if [ -r /etc/profile.d/sophon-media.sh ]; then
  . /etc/profile.d/sophon-media.sh
fi
exec ${target} "\$@"
EOF
  chmod 755 "${ROOTFS_DIR}/usr/bin/${name}"
}

for latest_dir in "${MEDIA_PREFIX}"/*-latest; do
  [ -d "${latest_dir}/bin" ] || continue
  latest_name="$(basename "${latest_dir}")"
  for bin in "${latest_dir}/bin/"*; do
    [ -e "${bin}" ] || continue
    name="$(basename "${bin}")"
    case "${name}" in
      *.sh) continue ;;
    esac
    if [ -e "${ROOTFS_DIR}/usr/bin/${name}" ] && ! head -n 1 "${ROOTFS_DIR}/usr/bin/${name}" 2>/dev/null | grep -q '^#!'; then
      continue
    fi
    write_wrapper "${name}" "/opt/sophon/${latest_name}/bin/${name}"
  done
done

update_auto_sh() {
  local auto_sh="$1"
  [ -f "${auto_sh}" ] || return 0
  sed -i 's|:/mnt/system/usr/lib/sophon-ffmpeg/lib||g' "${auto_sh}"
  sed -i 's|:/mnt/system/usr/lib/sophon-ffmpeg/bin||g' "${auto_sh}"
  if ! grep -q 'sophon-ffmpeg-latest' "${auto_sh}"; then
    sed -i 's|^export LD_LIBRARY_PATH="\(.*\)"$|export LD_LIBRARY_PATH="\1:/opt/sophon/sophon-ffmpeg-latest/lib:/opt/sophon/sophon-opencv-latest/lib:/opt/sophon/sophon-gstreamer-latest/lib:/opt/sophon/sophon-qt-latest/lib:/opt/sophon/sophon-weston-latest/lib"|' "${auto_sh}"
    sed -i 's|^export PATH="\(.*\)"$|export PATH="\1:/opt/sophon/sophon-ffmpeg-latest/bin:/opt/sophon/sophon-opencv-latest/bin:/opt/sophon/sophon-gstreamer-latest/bin:/opt/sophon/sophon-sample-latest/bin:/opt/sophon/sophon-weston-latest/bin"|' "${auto_sh}"
  fi
}

update_auto_sh "${ROOTFS_DIR}/system/auto.sh"
update_auto_sh "${ROOTFS_DIR}/mnt/system/auto.sh"

if [ -n "${QEMU_AARCH64}" ] && [ -x "${ROOTFS_DIR}/sbin/ldconfig" ]; then
  "${QEMU_AARCH64}" "${ROOTFS_DIR}/sbin/ldconfig" -r "${ROOTFS_DIR}" || true
fi
