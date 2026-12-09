#!/usr/bin/env bash
#
# Compare the data caches lib/data/*.raw made by the game with the
# reference copies in tests/ref-raw/, byte by byte, except for the
# pointers in the file headers.
#
# Usage: tests/compare-raw.sh DIR [REFDIR]
#
#   DIR     directory with the .raw files to check, for example the data/
#           directory of a lib copy kept by "tests/ptyrun.py --keep-lib".
#   REFDIR  reference directory (default: ref-raw next to this script).
#
# Every reference file must have a copy in DIR, and DIR must have no
# other .raw files.  A copy must have the same length and the same bytes
# as the reference file, except bytes 40-71 (bytes are counted from 0).
#
# A .raw file starts with the "header" struct of src/init.h, which
# init_info() in src/init2.c writes as it is in memory.  On a 64-bit
# (LP64) system the struct is 72 bytes, and bytes 40-71 are four pointers
# (info_ptr, name_ptr, text_ptr, parse_info_txt) that change from run to
# run; the reference files have zeros there.  So both files must have
# this header: at least 72 bytes, and head_size (bytes 8-15,
# little-endian) equal to 72.  If not (on a 32-bit or big-endian system
# the header is laid out differently, and bytes 40-71 are not the
# pointers), the status is BADHEADER.
#
# Statuses: same, DIFFERENT, BADHEADER, MISSING (no copy in DIR), EXTRA
# (no reference file), ERROR (a file cannot be read).  DIFFERENT and
# BADHEADER are followed by the reason.
#
# Exit status: 0 if every file is the same; 1 if some file is not, or is
# extra; 2 on a usage error, when there is no reference data yet
# (tests/ref-raw/ is made by task T0.3), or when python3 is not found.
#
# Only bash and python3 are used, so the script runs on macOS (bash 3.2)
# and Linux alike.  python3 compares the bytes because the cmp options
# that skip bytes differ between BSD and GNU cmp.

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

if ! command -v python3 >/dev/null 2>&1; then
	echo "compare-raw: python3 not found" >&2
	exit 2
fi

# Compares a reference file (argv[1]) with its copy (argv[2]) and prints
# the status, followed by the reason for DIFFERENT and BADHEADER.  Exits
# with a non-zero status if a file cannot be read.
compare_py='
import sys

HEAD_SIZE = 72  # sizeof(header) on LP64
PTRS = 40       # bytes 40-71 are the four pointers

def header_problem(data):
    if len(data) < HEAD_SIZE:
        return "%d bytes, shorter than the header" % len(data)
    size = int.from_bytes(data[8:16], "little")
    if size != HEAD_SIZE:
        return "head_size %d, not %d" % (size, HEAD_SIZE)
    return None

try:
    with open(sys.argv[1], "rb") as f:
        ref = f.read()
    with open(sys.argv[2], "rb") as f:
        new = f.read()
except OSError as e:
    sys.exit("compare-raw: %s" % e)

bad = []
for which, data in (("DIR", new), ("reference", ref)):
    problem = header_problem(data)
    if problem:
        bad.append("%s: %s" % (which, problem))
if bad:
    print("BADHEADER (%s)" % "; ".join(bad))
elif len(new) != len(ref):
    print("DIFFERENT (%d bytes, reference %d)" % (len(new), len(ref)))
elif new[:PTRS] != ref[:PTRS] or new[HEAD_SIZE:] != ref[HEAD_SIZE:]:
    first = next(i for i in range(len(new))
                 if (i < PTRS or i >= HEAD_SIZE) and new[i] != ref[i])
    print("DIFFERENT (first difference at byte %d)" % first)
else:
    print("same")
'

problems=0
for r in "${refs[@]}"; do
	name=${r##*/}
	reason=
	if [ ! -f "$dir/$name" ]; then
		status=MISSING
	elif out=$(python3 -c "$compare_py" "$r" "$dir/$name") &&
		[ -n "$out" ]; then
		status=${out%% *}
		reason=${out#"$status"}
	else
		status=ERROR
	fi
	[ "$status" = same ] || problems=$((problems + 1))
	printf '%-10s %s%s\n' "$status" "$name" "$reason"
done

for f in "$dir"/*.raw; do
	name=${f##*/}
	if [ ! -e "$ref/$name" ]; then
		printf '%-10s %s\n' EXTRA "$name"
		problems=$((problems + 1))
	fi
done

if [ $problems -eq 0 ]; then
	echo "compare-raw: OK: ${#refs[@]} files match $ref" \
		"(header pointers, bytes 40-71, not compared)"
	exit 0
fi
echo "compare-raw: FAIL: $problems problem(s) against $ref"
exit 1
