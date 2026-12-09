#!/usr/bin/env bash
#
# Compare the data caches lib/data/*.raw made by the game with the
# reference copies in tests/ref-raw/, byte by byte.
#
# Usage: tests/compare-raw.sh DIR [REFDIR]
#
#   DIR     directory with the .raw files to check, for example the data/
#           directory of a lib copy kept by "tests/ptyrun.py --keep-lib".
#   REFDIR  reference directory (default: ref-raw next to this script).
#
# Every reference file must have an identical copy in DIR, and DIR must
# have no other .raw files.
#
# Exit status: 0 if all files are identical; 1 if a file differs, is
# missing or is extra; 2 on a usage error or when there is no reference
# data yet (tests/ref-raw/ is made by task T0.3).
#
# Only bash and cmp are used, so the script runs on macOS (bash 3.2)
# and Linux alike.

if [ $# -lt 1 ] || [ $# -gt 2 ]; then
	echo "usage: $0 DIR [REFDIR]" >&2
	exit 2
fi

dir=$1
if [ $# -eq 2 ]; then
	ref=$2
else
	ref=$(cd "$(dirname "$0")" && pwd)/ref-raw
fi

if [ ! -d "$dir" ]; then
	echo "compare-raw: no such directory: $dir" >&2
	exit 2
fi
if [ ! -d "$ref" ]; then
	echo "compare-raw: no reference data: $ref does not exist" \
		"(it is made by task T0.3)" >&2
	exit 2
fi

shopt -s nullglob
refs=("$ref"/*.raw)
if [ ${#refs[@]} -eq 0 ]; then
	echo "compare-raw: no reference data: no .raw files in $ref" >&2
	exit 2
fi

problems=0
for r in "${refs[@]}"; do
	name=${r##*/}
	if [ ! -f "$dir/$name" ]; then
		status=MISSING
	else
		cmp -s "$r" "$dir/$name"
		case $? in
		0) status=same ;;
		1) status=DIFFERENT ;;
		*) status=ERROR ;;
		esac
	fi
	[ "$status" = same ] || problems=$((problems + 1))
	printf '%-10s %s\n' "$status" "$name"
done

for f in "$dir"/*.raw; do
	name=${f##*/}
	if [ ! -e "$ref/$name" ]; then
		printf '%-10s %s\n' EXTRA "$name"
		problems=$((problems + 1))
	fi
done

if [ $problems -eq 0 ]; then
	echo "compare-raw: OK: ${#refs[@]} files identical to $ref"
	exit 0
fi
echo "compare-raw: FAIL: $problems problem(s) against $ref"
exit 1
