#!/usr/bin/env bash
#
# Compare the assembly code of the C sources in the working tree with the
# assembly code of the KOI8-R sources of a git revision.
#
# Usage: tests/compare-asm.sh REVISION
#
#   REVISION  a git revision whose C sources are KOI8-R, for example
#             3ed5ef4, the last commit before task T1.2 converted them to
#             UTF-8.
#
# The game keeps its text in KOI8-R.  The UTF-8 sources are compiled with
# -fexec-charset=KOI8-R, so every string and character constant must
# come out as the same KOI8-R bytes as from the KOI8-R sources.  Then the
# assembly code is the same, too.
#
# Everything happens in a temporary directory; the tree is not changed.
#
# 1. The working tree: the files that git knows are copied, as in
#    tests/README.md, and configured there with CC.  The Lua bindings
#    src/l-*.c are not in git: make builds src/lua/ (tolua among it) and
#    generates them from src/l-*.pkg, as in the real build.
# 2. REVISION: src/ of it is unpacked with git archive.  It gets
#    src/autoconf.h of the configured copy and that tolua, and the same
#    commands generate its l-*.c from its own l-*.pkg.
# 3. Every .c file that make compiles is compiled with -S -g0, once from
#    each tree.  The files are angband_SOURCES and ANGBAND_OBJS (the
#    objects that configure adds, such as maid-x11.o) in src/, and
#    liblua_a_SOURCES and tolua_SOURCES in src/lua/.  The command is
#    COMPILE of the Makefile in that directory, so -D, -I and CFLAGS are
#    the same for both trees:
#      - working tree: COMPILE as make runs it, with the character set
#        options from configure (ANGBAND_CHARSET_CFLAGS) in src/ and
#        none in src/lua/;
#      - REVISION: COMPILE without ANGBAND_CHARSET_CFLAGS, followed by
#        -finput-charset=KOI8-R -fexec-charset=KOI8-R, in both
#        directories.
# 4. The two assembly files are compared without the .file and .ident
#    lines (file name and compiler version).
#
# Code under #ifdef for other systems (WINDOWS, USE_X11 and so on) is not
# compiled here, so this comparison does not see it.
#
# CC is the compiler, gcc-16 by default (GCC from Homebrew on macOS); for
# example CC=gcc on Linux.  MAKE is make by default.
#
# Statuses: same, DIFFERENT (the start of the diff follows), MISSING (the
# file is not in REVISION), ERROR (it could not be compiled or generated;
# the end of the messages follows).
#
# Exit status: 0 if every file has the same assembly code; 1 if not; 2 on
# a usage error, or if the copy, configure or the build of src/lua/
# failed.
#
# The script uses bash, git, make, tar, sed, cmp and diff, so it runs on
# macOS (bash 3.2) and on Linux.  See "tests/compare-asm.sh" in
# tests/README.md.

OLD_CHARSET_CFLAGS="-finput-charset=KOI8-R -fexec-charset=KOI8-R"

if [ $# -ne 1 ] || [ -z "$1" ]; then
	echo "usage: $0 REVISION" >&2
	exit 2
fi
rev=$1

: "${CC:=gcc-16}"
: "${MAKE:=make}"
export CC

top=$(cd "$(dirname "$0")/.." && pwd) || exit 2

fail() {
	echo "compare-asm: $*" >&2
	exit 2
}

for prog in git "$MAKE" tar sed cmp diff; do
	command -v "$prog" >/dev/null 2>&1 || fail "$prog not found"
done
command -v "${CC%% *}" >/dev/null 2>&1 ||
	fail "compiler ${CC%% *} not found; set CC, for example CC=gcc"

if ! hash=$(git -C "$top" rev-parse --verify --quiet "$rev^{commit}"); then
	fail "no such revision in $top: $rev"
fi

tmp=$(mktemp -d "${TMPDIR:-/tmp}/compare-asm.XXXXXX") ||
	fail "cannot make a temporary directory"
trap 'rm -rf "$tmp"' EXIT
trap 'exit 2' INT TERM

new=$tmp/new
old=$tmp/old
asm=$tmp/asm
log=$tmp/prepare.log
mkdir "$new" "$old" "$asm" || exit 2

label=$rev
[ "${hash#"$rev"}" != "$hash" ] || label="$rev (${hash:0:7})"
echo "compare-asm: $label (KOI8-R sources) against the working tree $top"
echo "compare-asm: CC=$CC: $($CC --version 2>&1 | head -n 1)"

# Prints the last lines of the log and stops.
fail_log() {
	tail -n 30 "$log" >&2
	fail "$@"
}

# 1. The working tree, configured.
(cd "$top" && git ls-files -z --cached --others --exclude-standard |
	tar --null -T - -cf -) | tar -xpf - -C "$new"
st=("${PIPESTATUS[@]}")
[ "${st[*]}" = "0 0" ] || fail "copying the working tree failed"

# 2. src/ of REVISION.
git -C "$top" archive "$rev" src | tar -xf - -C "$old"
st=("${PIPESTATUS[@]}")
[ "${st[*]}" = "0 0" ] || fail "git archive $rev src failed"

echo "compare-asm: ./configure (log: last lines on failure)"
(cd "$new" && ./configure) >"$log" 2>&1 || fail_log "configure failed"
cp "$new/src/autoconf.h" "$old/src/autoconf.h" || exit 2

# Prints the values of make variables of the Makefile in directory $1,
# one per line: "mkvar DIR NAME... [-- VAR=VALUE...]".
cat >"$tmp/print.mk" <<'EOF'
compare-asm-print-%:
	@:$(info $($*))
EOF
mkvar() {
	local dir=$1 targets=()
	shift
	while [ $# -gt 0 ] && [ "$1" != -- ]; do
		targets+=("compare-asm-print-$1")
		shift
	done
	[ "${1-}" = -- ] && shift
	"$MAKE" -s --no-print-directory -C "$dir" -f Makefile \
		-f "$tmp/print.mk" "${targets[@]}" "$@"
}

# The directories and the variables that list what make compiles there.
dirs=(src src/lua)
vars_src="angband_SOURCES ANGBAND_OBJS"
vars_src_lua="liblua_a_SOURCES tolua_SOURCES"

files=()
generated=()
for dir in "${dirs[@]}"; do
	case $dir in
	src) vars=$vars_src ;;
	src/lua) vars=$vars_src_lua ;;
	esac
	# shellcheck disable=SC2086
	list=$(mkvar "$new/$dir" $vars) || fail "make failed in $dir"
	for f in $list; do
		case $f in
		*.c) ;;
		*.o) f=${f%.o}.c ;;
		*) continue ;;
		esac
		files+=("$dir/$f")
		[ -e "$new/$dir/$f" ] || generated+=("$dir/$f")
	done
done
[ ${#files[@]} -gt 0 ] || fail "no source files found in the Makefiles"

# Generated sources (the Lua bindings): make builds src/lua/ first, as
# the real build does (SUBDIRS), and its tolua makes them.  The commands
# come from "make -n" and run in both trees.
gen_error=
if [ ${#generated[@]} -gt 0 ]; then
	echo "compare-asm: make in src/lua, then generate" \
		"${#generated[@]} file(s): ${generated[*]}"
	"$MAKE" -C "$new/src/lua" >>"$log" 2>&1 ||
		fail_log "make in src/lua failed"
	cp "$new/src/lua/tolua" "$old/src/lua/tolua" || exit 2
	for g in "${generated[@]}"; do
		dir=${g%/*}
		name=${g##*/}
		cmd=$(cd "$new/$dir" &&
			"$MAKE" -s -n --no-print-directory "$name" 2>>"$log")
		if [ -z "$cmd" ] ||
			! (cd "$new/$dir" && eval "$cmd") >>"$log" 2>&1 ||
			! (cd "$old/$dir" && eval "$cmd") >>"$log" 2>&1 ||
			[ ! -f "$new/$g" ] || [ ! -f "$old/$g" ]; then
			gen_error="$gen_error $g"
		fi
	done
fi

# The compile commands: COMPILE of each Makefile (see the top).
squeeze() {
	tr -s ' ' <<<"$1" | sed 's/ $//'
}
for dir in "${dirs[@]}"; do
	key=${dir//\//_}
	c_new=$(mkvar "$new/$dir" COMPILE) ||
		fail "make failed in $dir"
	c_old=$(mkvar "$new/$dir" COMPILE -- ANGBAND_CHARSET_CFLAGS=) ||
		fail "make failed in $dir"
	c_new=$(squeeze "$c_new -S -g0")
	c_old=$(squeeze "$c_old $OLD_CHARSET_CFLAGS -S -g0")
	case "$c_new $c_old" in
	*"$tmp"*)
		fail "the compile command of $dir names the temporary" \
			"directory, so it would not be the same for both trees:" \
			"$c_new"
		;;
	esac
	eval "cmd_new_$key=\$c_new"
	eval "cmd_old_$key=\$c_old"
	echo "compare-asm: $dir/ working tree: $c_new"
	echo "compare-asm: $dir/ $rev: $c_old"
done

# compile TREE DIR NAME COMMAND OUT: compiles TREE/DIR/NAME to OUT; the
# messages of the compiler go to OUT.log.
compile() {
	(cd "$1/$2" && eval "$4"' -o "$5" "$3"') >"$5.log" 2>&1
}

# The assembly code without the lines that may differ: the source file
# name and the compiler version.
strip_asm() {
	LC_ALL=C sed -e '/^[[:space:]]*\.file[[:space:]]/d' \
		-e '/^[[:space:]]*\.ident[[:space:]]/d' "$1"
}

problems=0
count_src=0
count_src_lua=0
for f in "${files[@]}"; do
	dir=${f%/*}
	name=${f##*/}
	key=${dir//\//_}
	eval "c_new=\$cmd_new_$key"
	eval "c_old=\$cmd_old_$key"
	eval "count_$key=\$((count_$key + 1))"
	mkdir -p "$asm/new/$dir" "$asm/old/$dir"
	s_new=$asm/new/${f%.c}.s
	s_old=$asm/old/${f%.c}.s
	reason=
	case " $gen_error " in
	*" $f "*)
		status=ERROR
		reason=" (could not be generated, see below)"
		;;
	*)
		if [ ! -f "$old/$f" ]; then
			status=MISSING
			reason=" (not in $rev)"
		else
			compile "$new" "$dir" "$name" "$c_new" "$s_new" &
			p_new=$!
			compile "$old" "$dir" "$name" "$c_old" "$s_old" &
			p_old=$!
			wait $p_new
			st_new=$?
			wait $p_old
			st_old=$?
			if [ $st_new -ne 0 ] || [ $st_old -ne 0 ]; then
				status=ERROR
				reason=" (the compiler failed)"
			else
				strip_asm "$s_new" >"$s_new.cmp"
				strip_asm "$s_old" >"$s_old.cmp"
				if cmp -s "$s_old.cmp" "$s_new.cmp"; then
					status=same
				else
					status=DIFFERENT
				fi
			fi
		fi
		;;
	esac
	printf '%-10s %s%s\n' "$status" "$f" "$reason"
	[ "$status" = same ] && continue
	problems=$((problems + 1))
	if [ "$status" = DIFFERENT ]; then
		diff "$s_old.cmp" "$s_new.cmp" | head -n 8 | sed 's/^/    /'
	elif [ "$reason" = " (the compiler failed)" ]; then
		for l in "$s_old.log" "$s_new.log"; do
			[ -s "$l" ] && tail -n 5 "$l" | sed 's/^/    /'
		done
	fi
done

if [ -n "$gen_error" ]; then
	echo "compare-asm: could not generate:$gen_error; the end of the log:"
	tail -n 15 "$log" | sed 's/^/    /'
fi

total=${#files[@]}
detail="src/ $count_src, src/lua/ $count_src_lua"
[ ${#generated[@]} -eq 0 ] ||
	detail="$detail; ${#generated[@]} of them generated by make"
if [ $problems -eq 0 ]; then
	echo "compare-asm: OK: all $total files compile to the same assembly" \
		"code ($detail)"
	exit 0
fi
echo "compare-asm: FAIL: $problems of $total files differ or could not be" \
	"compared ($detail)"
exit 1
