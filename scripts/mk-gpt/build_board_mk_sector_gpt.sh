#!/bin/bash
set -e

ROOT=$(cd "$(dirname "$0")" && pwd)
CC=${BOARD_CC:-$ROOT/../../../host-tools/gcc/arm-gnu-toolchain-11.3.rel1-x86_64-aarch64-none-linux-musl/bin/aarch64-none-linux-musl-gcc}
STRIP=${BOARD_STRIP:-$ROOT/../../../host-tools/gcc/arm-gnu-toolchain-11.3.rel1-x86_64-aarch64-none-linux-musl/bin/aarch64-none-linux-musl-strip}
CACHE=${BOARD_CACHE:-$ROOT/.board-build}
PREFIX=$CACHE/prefix
LIBXML2_VER=2.11.7
UTIL_LINUX_VER=2.39.3

mkdir -p "$CACHE" "$PREFIX"

if [ ! -f "$PREFIX/lib/libxml2.a" ] || [ ! -f "$PREFIX/lib/libuuid.a" ]; then
	if [ ! -f "$CACHE/libxml2-${LIBXML2_VER}.tar.xz" ]; then
		curl -fsSL -o "$CACHE/libxml2-${LIBXML2_VER}.tar.xz" \
			"https://download.gnome.org/sources/libxml2/2.11/libxml2-${LIBXML2_VER}.tar.xz"
	fi
	if [ ! -f "$CACHE/util-linux-${UTIL_LINUX_VER}.tar.xz" ]; then
		curl -fsSL -o "$CACHE/util-linux-${UTIL_LINUX_VER}.tar.xz" \
			"https://mirrors.edge.kernel.org/pub/linux/utils/util-linux/v2.39/util-linux-${UTIL_LINUX_VER}.tar.xz"
	fi

	rm -rf "$CACHE/libxml2-${LIBXML2_VER}" "$CACHE/util-linux-${UTIL_LINUX_VER}"
	tar -xf "$CACHE/libxml2-${LIBXML2_VER}.tar.xz" -C "$CACHE"
	tar -xf "$CACHE/util-linux-${UTIL_LINUX_VER}.tar.xz" -C "$CACHE"

	(
		cd "$CACHE/libxml2-${LIBXML2_VER}"
		./configure --host=aarch64-none-linux-musl --prefix="$PREFIX" \
			--disable-shared --enable-static --without-python --without-zlib \
			--without-lzma --without-iconv --without-icu --without-readline \
			--without-history CC="$CC" CFLAGS="-O2"
		make -j"$(nproc)"
		make install
	)

	(
		cd "$CACHE/util-linux-${UTIL_LINUX_VER}"
		./configure --host=aarch64-none-linux-musl --prefix="$PREFIX" \
			--disable-all-programs --enable-libuuid --disable-shared --enable-static \
			--without-python --without-systemd --without-udev CC="$CC" CFLAGS="-O2"
		make -j"$(nproc)"
		make install
	)
fi

"$CC" -static -O2 -Werror \
	-I "$PREFIX/include/libxml2" -I "$PREFIX/include" \
	"$ROOT/mk_sector_gpt.c" "$ROOT/crc.c" \
	-L "$PREFIX/lib" -lxml2 -luuid -lm \
	-o "$ROOT/../update_gpt.aarch64"
"$STRIP" "$ROOT/../update_gpt.aarch64"
