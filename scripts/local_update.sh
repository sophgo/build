#!/bin/bash
# Note:
#   This script must be executed with root privileges.
#
# Usage:
#   ./local_update.sh <md5_file> [skip_partition_flag] [recovery_arg]
# Args:
#   <md5_file>            Required. md5 list file, e.g. md5.txt
#   [skip_partition_flag] Optional. If present, skip partition check/update
#                         and md5 regeneration step.
#   [recovery_arg]        Optional. Extra third line written to /dev/mmcblk0p3
# Examples:
#   ./local_update.sh md5.txt
#   ./local_update.sh md5.txt skip
#   ./local_update.sh md5.txt skip my_recovery_param
#   ./local_update.sh md5.txt "" my_recovery_param

# this is se6 ota update script
if [ $# -lt 1  ] ; then
        echo "need md5 file"
        exit 1
fi

if [ "${OTA_DETACHED_SHRINK:-}" = "1" ]; then
    OTA_LOGFILE="${OTA_LOGFILE:-/var/log/local_update.log}"
    OTA_STATUS="${OTA_STATUS:-/dev/shm/local_ota_shrink.status}"
    exec >>"$OTA_LOGFILE" 2>&1
    trap 'echo $? > "$OTA_STATUS"' EXIT
fi

echo ">>>>>start upgrade app package..."

CHECK_SCRIPT="./check_partition_start_sector.sh"
COMPLETE_SCRIPT="./check_package_completeness.sh"
UPDATE_GPT_SCRIPT="./update_partition_gpt.sh"
SHRINK_SCRIPT="./shrink_data_fs.sh"
IGNORE_MD5_FILES=("md5.txt" "ota_versino.txt")
basepath=$(cd `dirname $0`; pwd)
if [ -n "${OTA_HOME:-}" ]; then
	basepath="$OTA_HOME"
fi
echo $basepath
cd $basepath
trap '' HUP
trap '' PIPE
case "$basepath" in
	/data|/data/*)
		if [ "$(cd "$(dirname "$0")"; pwd)" = "$basepath" ]; then
			cp "$basepath/$(basename "$0")" /dev/shm/local_update.sh
			exec env OTA_HOME="$basepath" bash /dev/shm/local_update.sh "$@"
		fi
		;;
esac

if [ "${OTA_DETACHED_SHRINK:-}" = "1" ]; then
    count=$#
    rootpath="/data/ota"
    cd /
    if [ ! -x "$basepath/$(basename "$SHRINK_SCRIPT")" ]; then
        echo "ERROR: $SHRINK_SCRIPT not found! OTA update aborted." >&2
        echo "update failed"
        exit 1
    fi
    if bash "$basepath/$(basename "$SHRINK_SCRIPT")" "$1"; then
        cd "$basepath"
        echo "✓ DATA filesystem shrink check passed."
    else
        cd "$basepath" 2>/dev/null || true
        echo "ERROR: DATA filesystem shrink failed! OTA update aborted." >&2
        exit 1
    fi
    echo ">>>>>upgrade package starting..."
    dd if=/dev/zero of=/dev/mmcblk0p3 bs=512 count=1
    if [ $# -ge 3 ] && [ -n "$3" ]; then
        echo -e "boot-recovery\n/DATA/ota\n$3" > /dev/mmcblk0p3
    else
        echo -e "boot-recovery\n/DATA/ota" > /dev/mmcblk0p3
    fi
    echo "update success"
    sync
    touch /dev/shm/local_ota_detached_done
    echo 0 > "$OTA_STATUS"
    reboot
    exit 0
fi

read_hw_chip() {
        local val=""
        val=$(busybox devmem 0x28100000 32 2>/dev/null)
        if [ -z "$val" ]; then
                val=$(sudo busybox devmem 0x28100000 32 2>/dev/null)
        fi
        val=$(printf '%s' "$val" | tr '[:upper:]' '[:lower:]' | tr -d ' \t\r\n')
        case "$val" in
                0x1686a200) echo "88a2" ;;
                0x16940000) echo "cv84x6" ;;
                *) echo "" ;;
        esac
}

echo ">>>>>chip type check ..."
PKG_CHIP=""
if [ -f chip.txt ]; then
        PKG_CHIP=$(tr -d ' \t\r\n' < chip.txt)
fi
HW_CHIP=$(read_hw_chip)
need_chip_check=false
case "$HW_CHIP" in
        88a2|cv84x6) need_chip_check=true ;;
esac
case "$PKG_CHIP" in
        88a2|cv84x6) need_chip_check=true ;;
esac
if [ "$need_chip_check" = true ]; then
        if [ -z "$HW_CHIP" ]; then
                echo ">>>>> cannot identify current chip from 0x28100000, stop upgrade..."
                echo "update failed"
                exit 1
        fi
        if [ -z "$PKG_CHIP" ]; then
                echo ">>>>> chip.txt not found in upgrade package, stop upgrade..."
                echo "update failed"
                exit 1
        fi
        if [ "$HW_CHIP" != "$PKG_CHIP" ]; then
                echo ">>>>> chip mismatch: current is ${HW_CHIP}, package is ${PKG_CHIP}, stop upgrade..."
                echo "update failed"
                exit 1
        fi
        echo ">>>>> chip type check passed: ${HW_CHIP}"
fi

echo ">>>>>md5sum check ..."
rm -rf ota_versino.txt
md5sum -c "$1" > ota_versino.txt 2>&1
ret=$?
count=$#
rootpath="/data/ota"
skip_partition_ops=false
if [ $# -ge 2 ] && [ -n "$2" ]; then
    skip_partition_ops=true
fi

# collect real failed files except those in IGNORE_MD5_FILES
FAILED_LINES=""
while IFS= read -r line; do
    # only care lines ending with 'FAILED'
    echo "$line" | grep -q "FAILED$" || continue
    file_name=${line%%:*}
    skip=false
    for ignore in "${IGNORE_MD5_FILES[@]}"; do
        if [ "$file_name" = "$ignore" ]; then
            skip=true
            break
        fi
    done
    if [ "$skip" = false ]; then
        FAILED_LINES+="${line}"$'\n'
    fi
done < ota_versino.txt

if [ $ret -ne 0 ] && [ -n "$FAILED_LINES" ]; then
    echo ">>>>> upgrade package is wrong stop upgrade..."
    echo ">>>>> md5 check failed for the following files:"
    printf "%s" "$FAILED_LINES"
    echo "update failed"
    exit 1
else
    echo ">>>>> md5 check passed."
    echo ">>>>> package completeness check ..."
    if [ ! -f "$COMPLETE_SCRIPT" ]; then
        echo "ERROR: $COMPLETE_SCRIPT not found! OTA update aborted." >&2
        echo "update failed"
        exit 1
    fi
    if bash "$COMPLETE_SCRIPT" "$1"; then
        echo "✓ Package completeness check passed."
    else
        echo "ERROR: Package completeness check failed! OTA update aborted." >&2
        echo "update failed"
        exit 1
    fi
    if [ "$skip_partition_ops" = true ]; then
        echo ">>>>> skip partition check/update/md5 regenerate by optional arg."
    else
        if bash "$CHECK_SCRIPT"; then
            echo "✓ Partition check passed."
        else
            echo "ERROR: Partition check failed! OTA update aborted." >&2
            exit 1
        fi
        if bash "$UPDATE_GPT_SCRIPT"; then
            echo "✓ Partition update passed."
        else
            echo "ERROR: Partition update failed! OTA update aborted." >&2
            exit 1
        fi
        md5sum * > md5.txt
        if [ ! -x "$SHRINK_SCRIPT" ]; then
            echo "ERROR: $SHRINK_SCRIPT not found! OTA update aborted." >&2
            exit 1
        fi
        cd /
        if bash "$basepath/$(basename "$SHRINK_SCRIPT")" "$1"; then
            cd "$basepath"
            echo "✓ DATA filesystem shrink check passed."
        else
            cd "$basepath"
            echo "ERROR: DATA filesystem shrink failed! OTA update aborted." >&2
            exit 1
        fi
        if [ -f /dev/shm/local_ota_detached_done ]; then
            rm -f /dev/shm/local_ota_detached_done
            exit 0
        fi
    fi
    echo ">>>>>upgrade package starting..."
    dd if=/dev/zero of=/dev/mmcblk0p3 bs=512 count=1
    if [ $# -ge 3 ] && [ -n "$3" ]; then
        echo -e "boot-recovery\n/DATA/ota\n$3" > /dev/mmcblk0p3
    else
        echo -e "boot-recovery\n/DATA/ota" > /dev/mmcblk0p3
    fi
    echo "update success"
    sync
    reboot
fi
