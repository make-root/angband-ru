#!/usr/bin/env bash
#
# Build and run the unit tests.
#
# Usage: tests/unit/run.sh
#
# A unit test is a C program, tests/unit/test_NAME.c, built together with
# the files of src/ that it tests (the list TESTS below).  It prints a
# line for every test function and exits with 0 if they all passed.
#
# The programs are compiled the way make compiles the game in src/: with
# GCC and the character set options -finput-charset=UTF-8
# -fexec-charset=KOI8-R (ANGBAND_CHARSET_CFLAGS of configure, see
# BUILDING.md), so the tests run the same code as the game.  CC names the
# compiler: by default gcc-16 if there is one (GCC from Homebrew on
# macOS), otherwise gcc.  CFLAGS are -O2 -g -Wall -Wextra by default.
#
# Everything is built in a temporary directory (in $TMPDIR, default
# /tmp), which is removed at the end; the tree is not changed.
#
# Exit status: 0 if every test program passed; 1 if some failed; 2 if a
# program could not be built, or the compiler does not take the options.
#
# The script needs only bash and the compiler, so it runs on macOS (bash
# 3.2) and on Linux.  See "tests/unit/run.sh" in tests/README.md.

CHARSET_CFLAGS="-finput-charset=UTF-8 -fexec-charset=KOI8-R"

# The tests: NAME (tests/unit/test_NAME.c), then the files of src/ that
# the program needs.
TESTS=(
	"koi8 z-koi8.c"
	"util z-util.c z-koi8.c"
	"locale z-koi8.c"
	"line z-koi8.c"
	"text z-koi8.c"
	"wchar z-koi8.c"
)

if [ $# -ne 0 ]; then
	echo "usage: $0" >&2
	exit 2
fi

fail() {
	echo "unit: $*" >&2
	exit 2
}

top=$(cd "$(dirname "$0")/../.." && pwd) || exit 2

if [ -z "${CC-}" ]; then
	if command -v gcc-16 >/dev/null 2>&1; then
		CC=gcc-16
	else
		CC=gcc
	fi
fi
: "${CFLAGS=-O2 -g -Wall -Wextra}"

command -v "${CC%% *}" >/dev/null 2>&1 ||
	fail "compiler ${CC%% *} not found; set CC, for example CC=gcc"

tmp=$(mktemp -d "${TMPDIR:-/tmp}/unit.XXXXXX") ||
	fail "cannot make a temporary directory"
trap 'rm -rf "$tmp"' EXIT
trap 'exit 2' INT TERM

echo "unit: CC=$CC: $($CC --version 2>&1 | head -n 1)"

# The character set options work as configure checks them: the UTF-8
# small letter a (U+0430, bytes D0 B0) becomes the KOI8-R byte 0xC1.
printf 'char test[(\047\320\260\047 == (char)0xC1) ? 1 : -1];\n' \
	>"$tmp/charset.c"
if ! $CC $CHARSET_CFLAGS -c -o "$tmp/charset.o" "$tmp/charset.c" \
	>"$tmp/charset.log" 2>&1; then
	cat "$tmp/charset.log" >&2
	fail "$CC does not turn UTF-8 into KOI8-R with $CHARSET_CFLAGS;" \
		"it must be GCC (on macOS for example CC=gcc-16)"
fi

# iconv(3), which test_koi8 compares with and src/z-koi8.c uses: in the C
# library on Linux (glibc), in libiconv on macOS.
cat >"$tmp/iconv.c" <<'EOF'
#include <iconv.h>
int main(void) { return iconv_open("UTF-8", "KOI8-R") == (iconv_t)-1; }
EOF
libs=
if ! $CC -o "$tmp/iconv" "$tmp/iconv.c" >/dev/null 2>&1; then
	libs=-liconv
	if ! $CC -o "$tmp/iconv" "$tmp/iconv.c" $libs >"$tmp/iconv.log" 2>&1
	then
		cat "$tmp/iconv.log" >&2
		fail "cannot link iconv_open(), with or without -liconv"
	fi
fi
echo "unit: iconv: ${libs:-in the C library}"

status=0
passed=0
summary=()
for t in "${TESTS[@]}"; do
	read -r name srcs <<<"$t"
	files=()
	for f in $srcs; do
		files+=("$top/src/$f")
	done
	prog=$tmp/test_$name

	echo
	echo "unit: build test_$name: tests/unit/test_$name.c and src/:" \
		"$srcs"
	if ! $CC $CFLAGS $CHARSET_CFLAGS -I"$top/src" -o "$prog" \
		"$top/tests/unit/test_$name.c" "${files[@]}" $libs; then
		summary+=("BUILD FAILED  test_$name")
		status=2
		continue
	fi

	echo "unit: run test_$name"
	(cd "$tmp" && "$prog")
	result=$?
	if [ "$result" = 0 ]; then
		summary+=("ok            test_$name")
		passed=$((passed + 1))
	else
		summary+=("FAILED ($result)  test_$name")
		[ "$status" = 2 ] || status=1
	fi
done

echo
echo "unit: summary"
printf '  %s\n' "${summary[@]}"
if [ "$status" = 0 ]; then
	echo "unit: OK: all $passed test program(s) passed"
else
	echo "unit: FAIL: $passed of ${#TESTS[@]} test program(s) passed"
fi
exit "$status"
