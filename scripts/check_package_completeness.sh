#!/bin/bash

md5_file="${1:-md5.txt}"

basepath=$(cd "$(dirname "$0")"; pwd)
cd "$basepath"

md5_has_file() {
	local file_name=$1
	local md5_path=$2
	awk -v f="$file_name" '{
		name=$2
		for (i=3; i<=NF; i++) name=name " " $i
		if (name==f) found=1
	} END { exit found ? 0 : 1 }' "$md5_path"
}

require_pkg_file() {
	local file_name=$1
	local md5_path=$2
	if [ ! -f "$file_name" ]; then
		echo ">>>>> missing package file: ${file_name}"
		return 1
	fi
	if ! md5_has_file "$file_name" "$md5_path"; then
		echo ">>>>> md5.txt does not include: ${file_name}"
		return 1
	fi
	return 0
}

check_partition_chunks() {
	local part_name=$1
	local md5_path=$2
	local chunk total expected_total="" count=0
	local idx
	local -a chunks=()
	shopt -s nullglob
	chunks=( "${part_name}".*-of-*.gz )
	shopt -u nullglob
	if [ ${#chunks[@]} -eq 0 ]; then
		echo ">>>>> partition ${part_name} has no image chunks"
		return 1
	fi
	for chunk in "${chunks[@]}"; do
		if [[ "$chunk" =~ ^${part_name}\.([0-9]+)-of-([0-9]+)\.gz$ ]]; then
			total=${BASH_REMATCH[2]}
			if [ -z "$expected_total" ]; then
				expected_total=$total
			elif [ "$expected_total" != "$total" ]; then
				echo ">>>>> partition ${part_name} chunk total mismatch: ${chunk}"
				return 1
			fi
			count=$((count + 1))
		else
			echo ">>>>> partition ${part_name} unexpected chunk name: ${chunk}"
			return 1
		fi
	done
	if [ -z "$expected_total" ] || [ "$count" -ne "$expected_total" ]; then
		echo ">>>>> partition ${part_name} chunks incomplete: found ${count}, expect ${expected_total:-0}"
		return 1
	fi
	idx=1
	while [ "$idx" -le "$expected_total" ]; do
		require_pkg_file "${part_name}.${idx}-of-${expected_total}.gz" "$md5_path" || return 1
		idx=$((idx + 1))
	done
	return 0
}

xml_file=""
boot_script=""
label=""
part_name=""
missing=0
f=""

if [ ! -f "$md5_file" ]; then
	echo ">>>>> md5 file ${md5_file} not found, stop upgrade..."
	exit 1
fi

xml_file=$(ls partition*.xml 2>/dev/null | head -n1)
if [ -z "$xml_file" ] || [ ! -f "$xml_file" ]; then
	echo ">>>>> partition xml not found, stop upgrade..."
	exit 1
fi

if [ -f boot.cmd ] && grep -q "boot_emmc.scr" boot.cmd; then
	boot_script="boot_emmc"
elif [ -f boot.cmd ] && grep -q "boot_nvme.scr" boot.cmd; then
	boot_script="boot_nvme"
elif [ -f boot.cmd ] && grep -q "boot_sata.scr" boot.cmd; then
	boot_script="boot_sata"
else
	echo ">>>>> cannot determine boot update script from boot.cmd, stop upgrade..."
	exit 1
fi

for f in boot.scr boot.cmd boot_fip.scr boot_fip.cmd fip.bin gpt.gz "$xml_file" \
	"${boot_script}.scr" "${boot_script}.cmd" "${boot_script}-gpt.scr" "${boot_script}-gpt.cmd"; do
	require_pkg_file "$f" "$md5_file" || missing=1
done

while IFS= read -r label; do
	[ -n "$label" ] || continue
	part_name=$(printf '%s' "$label" | tr '[:upper:]' '[:lower:]')
	require_pkg_file "${boot_script}-${part_name}.scr" "$md5_file" || missing=1
	require_pkg_file "${boot_script}-${part_name}.cmd" "$md5_file" || missing=1
	check_partition_chunks "$part_name" "$md5_file" || missing=1
done < <(sed -n 's/.*<partition[^>]*label="\([^"]*\)".*/\1/p' "$xml_file")

if [ "$missing" -ne 0 ]; then
	echo ">>>>> upgrade package is incomplete, stop upgrade..."
	exit 1
fi

echo ">>>>> package completeness check passed."
exit 0
