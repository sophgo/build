#!/bin/bash

trap '' HUP
trap '' PIPE

DATA_DEV="/dev/mmcblk0p6"
DATA_MOUNT="/data"
IGNORE_MD5_FILES=("md5.txt" "ota_versino.txt")

if [ -n "${SHRINK_BASEPATH:-}" ]; then
    basepath="$SHRINK_BASEPATH"
else
    basepath=$(cd "$(dirname "$0")"; pwd)
fi

md5_file="${1:-md5.txt}"

disk_sectors=$(cat /sys/block/mmcblk0/size)
last_usable=$((disk_sectors - 34))
data_start=$(cat /sys/class/block/mmcblk0p6/start)
block_count=$(dumpe2fs -h "$DATA_DEV" 2>/dev/null | awk -F: '/^Block count:/{gsub(/[[:space:]]/, "", $2); print $2}')
block_size=$(dumpe2fs -h "$DATA_DEV" 2>/dev/null | awk -F: '/^Block size:/{gsub(/[[:space:]]/, "", $2); print $2}')
if [ -z "$block_count" ] || [ -z "$block_size" ]; then
    echo "ERROR: Cannot read DATA filesystem size!" >&2
    exit 1
fi

fs_end=$((data_start + block_count * block_size / 512 - 1))
if [ "$fs_end" -le "$last_usable" ]; then
    echo "DATA filesystem already fits last usable sector $last_usable"
    exit 0
fi

case "$basepath" in
    /data|/data/*)
        if [ "${SHRINK_RELOCATED:-}" != "1" ]; then
            cp "$basepath/shrink_data_fs.sh" /dev/shm/shrink_data_fs.sh
            chmod +x /dev/shm/shrink_data_fs.sh
            export SHRINK_RELOCATED=1
            export SHRINK_BASEPATH="$basepath"
            exec bash /dev/shm/shrink_data_fs.sh "$md5_file"
        fi
        ;;
esac

new_part_sectors=$((last_usable - data_start + 1))
new_fs_bytes=$((new_part_sectors * 512 / block_size * block_size))
new_kb=$((new_fs_bytes / 1024))
echo "shrink DATA filesystem to ${new_kb}K before reclaiming backup GPT sectors..."
cd /
systemctl stop docker >/dev/null 2>&1 || true

protect_chain=" "
p=$$
found=0
while [ -n "$p" ] && [ "$p" -gt 0 ] 2>/dev/null; do
    protect_chain="$protect_chain$p "
    cmdline=$(tr '\0' ' ' < /proc/$p/cmdline 2>/dev/null)
    case "$cmdline" in
        *local_update.sh*) found=1; break ;;
    esac
    p=$(awk '{print $4}' /proc/$p/stat 2>/dev/null)
done
if [ "$found" != "1" ]; then
    protect_chain=" $$ "
fi

stop_holders() {
    local victims="" pid cmdline
    for pid in $(fuser -m "$DATA_DEV" 2>/dev/null | sed 's/^[^:]*://' | sed 's/[^0-9]/ /g'); do
        [ -z "$pid" ] && continue
        [ "$pid" = "$$" ] && continue
        case "$protect_chain" in
            *" $pid "*) continue ;;
        esac
        victims="$victims $pid"
    done
    [ -z "$victims" ] && return 1
    for pid in $victims; do
        cmdline=$(tr '\0' ' ' < /proc/$pid/cmdline 2>/dev/null)
        echo "stopping process holding $DATA_DEV: $pid ${cmdline}"
    done
    kill -9 $victims 2>/dev/null || true
    sleep 1
    return 0
}

for round in 1 2 3; do
    stop_holders || break
done

for round in 1 2 3; do
    fuser -m "$DATA_DEV" >/dev/null 2>&1 || break
    sleep 1
done

umount "$DATA_DEV" || umount -f "$DATA_DEV" || true
if grep -q "$DATA_DEV" /proc/mounts; then
    echo "ERROR: umount $DATA_DEV failed!" >&2
    echo "processes still holding it:"
    fuser -m "$DATA_DEV" 2>&1 >&2 || true
    mount "$DATA_DEV" "$DATA_MOUNT" >/dev/null 2>&1 || true
    exit 1
fi

e2fsck -fy "$DATA_DEV"
e2fsck_rc=$?
if [ "$e2fsck_rc" -gt 2 ]; then
    echo "ERROR: e2fsck $DATA_DEV failed!" >&2
    mount "$DATA_DEV" "$DATA_MOUNT" >/dev/null 2>&1 || true
    exit 1
fi

if ! resize2fs -f "$DATA_DEV" ${new_kb}K; then
    echo "ERROR: resize2fs $DATA_DEV -> ${new_kb}K failed!" >&2
    mount "$DATA_DEV" "$DATA_MOUNT" >/dev/null 2>&1 || true
    exit 1
fi

mount "$DATA_DEV" "$DATA_MOUNT" || mount -a
if ! grep -q "$DATA_DEV" /proc/mounts; then
    echo "ERROR: remount $DATA_MOUNT failed!" >&2
    exit 1
fi

block_count=$(dumpe2fs -h "$DATA_DEV" 2>/dev/null | awk -F: '/^Block count:/{gsub(/[[:space:]]/, "", $2); print $2}')
fs_end=$((data_start + block_count * block_size / 512 - 1))
if [ "$fs_end" -gt "$last_usable" ]; then
    echo "ERROR: DATA filesystem still exceeds last usable sector after shrink." >&2
    exit 1
fi

cd "$basepath"
echo "DATA filesystem shrink done."
echo "recheck md5 after DATA filesystem shrink..."
rm -rf ota_versino.txt
md5sum -c "$md5_file" > ota_versino.txt 2>&1
ret=$?
FAILED_LINES=""
while IFS= read -r line; do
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
    echo "upgrade package damaged after DATA filesystem shrink, stop upgrade..."
    echo "md5 check failed for the following files:"
    printf "%s" "$FAILED_LINES"
    exit 1
fi
echo "md5 check passed after DATA filesystem shrink."
exit 0
