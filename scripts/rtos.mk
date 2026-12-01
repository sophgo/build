# RT-Thread is the only little-core OS on cv190x (AliOS and FreeRTOS were
# retired). The firmware is produced by the cvi_rtt solution selected by the
# Kconfig scenario:
#   RTOS_SCENARIO_A -> c906l_audio  (audio offload)
#   RTOS_SCENARIO_B -> c906l_media  (full media offload, former AliOS role)
RTT_SOLUTION_PATH := ${RTT_PATH}/cvi_rtt
RTT_C906L_PATH    := ${RTT_PATH}/bsp/cvitek/c906_little
RTT_PROJECT_NAME  := $(if $(call qstrip,${CONFIG_RTT_PROJECT}),$(call qstrip,${CONFIG_RTT_PROJECT}),${PROJECT_FULLNAME})
RTT_SOLUTION_NAME := $(call qstrip,${CONFIG_RTT_SOLUTION})
RTT_INSTALL_PATH  := ${RTT_SOLUTION_PATH}/install/${RTT_SOLUTION_NAME}_${RTT_PROJECT_NAME}
RTT_EXEC_PATH     ?= ${TOP_DIR}/host-tools/gcc/Xuantie-900-gcc-elf-newlib-x86_64-V2.8.1/bin

.PHONY: rtt-clean rtt-build rtt-menuconfig c906l-fw-install

# Kept only so an old 'make rtos' fails loudly instead of building nothing.
rtos: memory-map
	$(call print_target)
	@echo "error: cv190x supports RT-Thread only; use 'make rtt'"; false

rtos-clean:
	$(call print_target)
	@true

-include ${BUILD_PATH}/output/${PROJECT_FULLNAME}/cvi_board_memmap.conf

# Scenario B must be built from a freshly re-derived .config: a stale one
# keeps RTOS_BUILD_IN_FIP=y and loses PARTITION_2, which would silently drop
# the 2nd partition from the image. Shared by rtt-build and fsbl-build.
define check-scenario-b-inputs
	@if [ "${CONFIG_RTOS_SCENARIO_B}" = "y" ] && { [ "${CONFIG_RTOS_BUILD_IN_FIP}" = "y" ] || [ "${CONFIG_PARTITION_2}" != "y" ]; }; then \
		echo "error: scenario B requires RTOS_BUILD_IN_FIP=n and PARTITION_2=y; rerun defconfig/olddefconfig"; exit 1; fi
endef

ifeq (${CONFIG_ENABLE_RTT},y)
rtt-build: memory-map $(OUTPUT_DIR)/rawimages
	$(call print_target)
	$(call check-scenario-b-inputs)
	${Q}cp -f ${CVI_BOARD_MEMMAP_H_PATH} ${RTT_C906L_PATH}/board/script/memmap/cvi_board_memmap.h
	${Q}cp -f ${CVI_BOARD_MEMMAP_LD_PATH} ${RTT_C906L_PATH}/board/script/memmap/cvi_board_memmap.ld
	${Q}rm -rf ${RTT_SOLUTION_PATH}/build/${RTT_SOLUTION_NAME}_${RTT_PROJECT_NAME} \
	          ${RTT_SOLUTION_PATH}/solutions/${RTT_SOLUTION_NAME}/rtthread.elf \
	          ${RTT_SOLUTION_PATH}/solutions/${RTT_SOLUTION_NAME}/rtthread.map
	cd ${RTT_SOLUTION_PATH} && \
		RTT_EXEC_PATH=${RTT_EXEC_PATH} bash -c "source envsetup.sh && \
		defconfig ${RTT_SOLUTION_NAME}_${RTT_PROJECT_NAME} && build_all"
# Compression is only valid for a standalone 2nd partition image: fip-packed
# images stay uncompressed, and the AOV path boots an uncompressed rtos.bin
# from rootfs. Reject a stale .config that still selects a compressed type.
	@if [ "$(call qstrip,${CONFIG_RTOS_COMPRESS_TYPE})" != "orig" ] && { [ "${CONFIG_RTOS_BUILD_IN_FIP}" = "y" ] || [ "${CONFIG_SUSPEND}" = "y" ]; }; then \
		echo "error: compressed RT-Thread image needs RTOS_BUILD_IN_FIP=n and SUSPEND=n; rerun defconfig/olddefconfig"; exit 1; fi
# Compress the image before it is wrapped with the BLCP_2ND header: the header
# records the compression type and size, and fsbl decompresses it into the run
# address (decompress() supports lz4 frames and lzma alone format).
ifeq ($(call qstrip,${CONFIG_RTOS_COMPRESS_TYPE}),lz4)
	${Q}cd ${RTT_INSTALL_PATH} && lz4 -zf yoc.bin yoc.bin.lz4 && mv -f yoc.bin.lz4 yoc.bin
else ifeq ($(call qstrip,${CONFIG_RTOS_COMPRESS_TYPE}),lzma)
	${Q}cd ${RTT_INSTALL_PATH} && lzma -zf yoc.bin && mv -f yoc.bin.lzma yoc.bin
endif
ifneq (${CONFIG_RTOS_BUILD_IN_FIP},y)
	${Q}cp ${RTT_INSTALL_PATH}/yoc.bin ${OUTPUT_DIR}/rawimages/
	$(Q)${BUILD_PATH}/scripts/rtos_header.py -v appendHeader \
		--BLCP_2ND_RUNADDR=${CVIMMAP_FSBL_C906L_START_ADDR} \
		--BLCP_2ND_COMP_ADDR=${CVIMMAP_RTOS_COMPRESS_BIN_ADDR} \
		--BLCP_2ND_COMP_TYPE=${CONFIG_RTOS_COMPRESS_TYPE} \
		${OUTPUT_DIR}/rawimages/yoc.bin ${OUTPUT_DIR}/rawimages/yoc.bin
	$(call raw2cimg,yoc.bin)
endif
else
# No little core on this board (ENABLE_RTT=n): keep the target a no-op so a
# stale build_rtt call does not fall into an empty solution path.
rtt-build: memory-map
	$(call print_target)
	@echo "RT-Thread is disabled (CONFIG_ENABLE_RTT=n), nothing to build"
endif

rtt-clean:
ifeq (${CONFIG_ENABLE_RTT},y)
	$(call print_target)
	${Q}rm -rf ${RTT_INSTALL_PATH}
endif

# AOV single-core: install the C906L RT-Thread image into rootfs so the
# c906l driver can load /lib/firmware/rtos.bin at runtime.
C906L_FW_PATH := $(OUTPUT_DIR)/rootfs/lib/firmware/rtos.bin
ifeq (${CONFIG_SUSPEND},y)
ifeq (${CONFIG_ENABLE_RTT},y)
c906l-fw-install: rtt-build rootfs-prepare
	$(call print_target)
	@if [ "$(call qstrip,${CONFIG_RTOS_COMPRESS_TYPE})" != "orig" ]; then \
		echo "error: AOV boots rtos.bin from rootfs and the kernel loader does not decompress it; keep the RTOS image compression at orig"; exit 1; fi
	${Q}install -D -m 644 ${RTT_INSTALL_PATH}/yoc.bin $(C906L_FW_PATH)
else
# SUSPEND without a little core: rtt-build is a no-op, so there is no image
# to install. Report it instead of failing on a missing yoc.bin.
c906l-fw-install: rootfs-prepare
	$(call print_target)
	@echo "RT-Thread is disabled (CONFIG_ENABLE_RTT=n): skip c906l firmware install"
endif
else
# Normal mode: drop a stale firmware left by a previous AOV build.
c906l-fw-install: rootfs-prepare
	$(call print_target)
	${Q}rm -f $(C906L_FW_PATH)
endif

rtt-menuconfig:
ifeq (${CONFIG_ENABLE_RTT},y)
	$(call print_target)
	@echo "run: cd $(RTT_SOLUTION_PATH) && source envsetup.sh && menuconfig $(CONFIG_RTT_SOLUTION)_${RTT_PROJECT_NAME}"
else
	@echo "RT-Thread is disabled (CONFIG_ENABLE_RTT=n)"
endif

rtt: rtt-build
