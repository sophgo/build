#!/bin/bash

SYSTEM_DIR=$1

# Flash size from CONFIG_SPINOR_SIZE_MB, unset/0 is treated as the smallest
# (16MB) so the image always fits
SPINOR_SIZE_MB=${SPINOR_SIZE_MB:-0}
[[ ${SPINOR_SIZE_MB} -gt 0 ]] || SPINOR_SIZE_MB=16
echo "clean_rootfs: ${SPINOR_SIZE_MB}MB spinor"

# ---- all sizes ----
if [[ ${STORAGE_TYPE} == "spinor" || ${STORAGE_TYPE} == "spinand" ]];then
rm -rf $SYSTEM_DIR/mnt/system/usr/*
rm -rf $SYSTEM_DIR/mnt/system/lib/*
fi

sed -i "/sophon_tpu/d" $SYSTEM_DIR/mnt/system/ko/loadsystemko.sh
rm -rf $SYSTEM_DIR/mnt/system/ko/sophon_tpu.ko

# S23ntp uses /bin/ntpd, /usr/sbin/ntpd is a duplicate
rm -f $SYSTEM_DIR/usr/sbin/ntpd

# ---- wifi/bt: only kept when the wireless drivers are built in ----
if ! grep -q "^CONFIG_CP_EXT_WIRELESS=y" ${BUILD_PATH}/.config 2>/dev/null; then
rm -rf $SYSTEM_DIR/mnt/system/ko/3rd/*
rm -f $SYSTEM_DIR/usr/sbin/wpa_* $SYSTEM_DIR/usr/sbin/hostapd $SYSTEM_DIR/usr/bin/hostapd_cli
rm -f $SYSTEM_DIR/usr/lib/libnl*
rm -f $SYSTEM_DIR/lib/firmware/iwlwifi*
rm -f $SYSTEM_DIR/etc/wpa_supplicant.conf $SYSTEM_DIR/etc/hostapd.conf $SYSTEM_DIR/etc/network/hostapd.conf
fi

# ---- <= 16MB: drop hdmi and debug/network tools to fit ROOTFS (bmtpu.ko kept) ----
if [[ ${SPINOR_SIZE_MB} -le 16 ]]; then
sed -i "/soph_hdmi/d" $SYSTEM_DIR/mnt/system/ko/loadsystemko.sh
rm -f $SYSTEM_DIR/mnt/system/ko/soph_hdmi.ko
rm -f $SYSTEM_DIR/usr/bin/gdbserver
rm -f $SYSTEM_DIR/usr/sbin/sshd $SYSTEM_DIR/usr/bin/ssh $SYSTEM_DIR/usr/bin/ssh-* $SYSTEM_DIR/usr/bin/scp $SYSTEM_DIR/usr/bin/sftp
rm -f $SYSTEM_DIR/usr/libexec/ssh-* $SYSTEM_DIR/usr/libexec/sftp-server
rm -f $SYSTEM_DIR/etc/init.d/S26sshd
rm -rf $SYSTEM_DIR/usr/share/arp-scan
rm -f $SYSTEM_DIR/usr/bin/arp-scan $SYSTEM_DIR/usr/bin/arp-fingerprint $SYSTEM_DIR/usr/bin/get-iab $SYSTEM_DIR/usr/bin/get-oui
rm -f $SYSTEM_DIR/usr/lib/libpcap*
rm -f $SYSTEM_DIR/usr/bin/iperf3 $SYSTEM_DIR/usr/lib/libiperf* $SYSTEM_DIR/lib/libiperf*
rm -f $SYSTEM_DIR/usr/sbin/dropbear $SYSTEM_DIR/usr/bin/dropbearkey $SYSTEM_DIR/usr/bin/dropbearconvert $SYSTEM_DIR/usr/bin/dbclient
# libssl/libcrypto 1.1 and libevent are only used by libiperf/each other
rm -f $SYSTEM_DIR/usr/lib/libssl.so* $SYSTEM_DIR/usr/lib/libcrypto.so* $SYSTEM_DIR/usr/lib/libevent*

# xfsprogs, e2tools, fio, evtest, spidev_test, decode-dimms: debug/bench only
rm -f $SYSTEM_DIR/usr/bin/xfs_* $SYSTEM_DIR/usr/bin/mkfs.xfs $SYSTEM_DIR/sbin/fsck.xfs
rm -f $SYSTEM_DIR/usr/bin/e2cp $SYSTEM_DIR/usr/bin/e2ln $SYSTEM_DIR/usr/bin/e2ls $SYSTEM_DIR/usr/bin/e2mkdir \
      $SYSTEM_DIR/usr/bin/e2mv $SYSTEM_DIR/usr/bin/e2rm $SYSTEM_DIR/usr/bin/e2tail
rm -f $SYSTEM_DIR/usr/bin/fio $SYSTEM_DIR/usr/bin/evtest $SYSTEM_DIR/usr/sbin/spidev_test $SYSTEM_DIR/usr/bin/decode-dimms
# UBI/NAND tools are useless on spinor (flash_erase/mtd_debug kept)
rm -f $SYSTEM_DIR/usr/sbin/ubi* $SYSTEM_DIR/usr/sbin/mkfs.ubifs
# mtp-server/adbd: USB gadget is disabled; libcrypto 1.0.0 is adbd only
rm -f $SYSTEM_DIR/usr/sbin/mtp-server $SYSTEM_DIR/lib/libmtpserver.so* $SYSTEM_DIR/usr/sbin/adbd $SYSTEM_DIR/lib/libcrypto.so.1.0*
# dbus (bt only) and its libexpat
rm -f $SYSTEM_DIR/usr/bin/dbus-* $SYSTEM_DIR/usr/libexec/dbus-* $SYSTEM_DIR/usr/lib/libdbus-1.so*
rm -rf $SYSTEM_DIR/etc/dbus-1 $SYSTEM_DIR/usr/share/dbus-1
rm -f $SYSTEM_DIR/usr/bin/xmlwf $SYSTEM_DIR/usr/lib/libexpat.so* $SYSTEM_DIR/lib/libexpat.so*
# libdevmapper has no user; libselinux is only used by it (and lacks libpcre)
rm -f $SYSTEM_DIR/lib/libdevmapper.so* $SYSTEM_DIR/lib/libselinux.so*
# static ldconfig is not needed at runtime
rm -f $SYSTEM_DIR/sbin/ldconfig
# sbin/udhcpd is a full standalone busybox, the /bin/busybox applet does the same
ln -sf ../bin/busybox $SYSTEM_DIR/sbin/udhcpd
# libgfortran has no user
rm -f $SYSTEM_DIR/lib/libgfortran.so* $SYSTEM_DIR/usr/lib/libgfortran.so*
fi

# ---- dead/duplicate files, all sizes ----
# 32-bit ARM binaries cannot run on this arm64 rootfs
rm -f $SYSTEM_DIR/sbin/fsck.fat $SYSTEM_DIR/lib/ld-linux-armhf.so.3
# /usr/lib/libstdc++ is a second (different) build of the same 6.0.29, keep /lib only
if [[ -f $SYSTEM_DIR/lib/libstdc++.so.6.0.29 ]]; then
rm -f $SYSTEM_DIR/usr/lib/libstdc++.so.6.0.29 $SYSTEM_DIR/usr/lib/libstdc++.so.6.0.29-gdb.py $SYSTEM_DIR/lib/libstdc++.so.6.0.29-gdb.py
ln -sf ../../lib/libstdc++.so.6.0.29 $SYSTEM_DIR/usr/lib/libstdc++.so.6.0.29
ln -sf libstdc++.so.6.0.29 $SYSTEM_DIR/lib/libstdc++.so
fi

# ---- board fixes, all sizes ----
# retrain reads saradc (iio:device0) to detect DDR sys num, but S99user
# (loadsystemko.sh) is disabled on spinor, so the ADC is missing and retrain
# guesses the sys num and hangs the bus (RCU stall). Load saradc first.
if ! grep -q soph_saradc $SYSTEM_DIR/etc/init.d/S01retrain.sh; then
	sed -i "s|^\./bin/retrain|insmod /mnt/system/ko/soph_saradc.ko\n&|" $SYSTEM_DIR/etc/init.d/S01retrain.sh
fi

# The bm1688 overlay S99user also runs loadsystemko.sh, which stays disabled on
# spinor (trimmed ko set). Replace it with the auto.sh part only.
cat > $SYSTEM_DIR/etc/init.d/S99user <<'EOF'
#!/bin/sh
${CVI_SHOPTS}
#
# Start user app: /mnt/data/auto.sh first, else /mnt/system/auto.sh
#
export USERDATAPATH=/mnt/data/
export SYSTEMPATH=/mnt/system/

case "$1" in
  start)
	echo "Starting app..."
	if [ -f $USERDATAPATH/auto.sh ]; then
		usleep 30000
		. $USERDATAPATH/auto.sh &
		exit 0
	fi
	if [ -f $SYSTEMPATH/auto.sh ]; then
		usleep 30000
		. $SYSTEMPATH/auto.sh &
	fi
	;;
  stop|restart|reload)
	;;
  *)
	echo "Usage: $0 {start|stop|restart}"
	exit 1
esac

exit 0
EOF
chmod 755 $SYSTEM_DIR/etc/init.d/S99user

du -sh $SYSTEM_DIR/* |sort -rh
du -sh $SYSTEM_DIR/mnt/* |sort -rh
du -sh $SYSTEM_DIR/mnt/system/* |sort -rh
du -sh $SYSTEM_DIR/mnt/system/lib/*  |sort -rh
du -sh $SYSTEM_DIR/mnt/system/data/install/* |sort -rh
du -sh $SYSTEM_DIR/usr/* |sort -rh
