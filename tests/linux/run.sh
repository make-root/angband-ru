#!/usr/bin/env bash
#
# Build the game and run tests in a Linux container (Debian stable, see
# tests/linux/Dockerfile).
#
# Usage: tests/linux/run.sh [--out DIR] [--] [COMMAND]...
#
# 1. Builds the image from tests/linux/Dockerfile.  Docker caches it, so
#    after the first build (a few minutes: it downloads Debian packages)
#    this takes a second or two.
# 2. Starts a container with the repository mounted read-only at /src and
#    copies the files that git knows (tracked and untracked, but not
#    ignored), with their modification times, into /build.
# 3. Runs ./configure && make in /build, and checks that this changed
#    none of the copied files: make must not run autoconf or automake.
# 4. Runs every COMMAND with bash in /build, in order, and prints a
#    summary.  Without COMMAND it runs the smoke test; the word "smoke"
#    stands for it among other commands.
#
# Inside the container the variable OUT names a directory for results.
# --out DIR copies it to DIR on the host (DIR must not exist): the build
# log, the screens and lib copies of the smoke test, and whatever the
# commands write there.
#
# Exit status: 0 if the build and every command passed; 1 if some command
# failed; 2 on a usage error, or if the image, the copy or the build
# failed.
#
# The same file runs inside the container: the host part starts it there
# as "bash /src/tests/linux/run.sh --in-container ...".
#
# See "Linux container" in tests/README.md.

IMAGE=angband-utf8-test

usage() {
	cat <<'EOF'
usage: tests/linux/run.sh [--out DIR] [--] [COMMAND]...

Builds the image from tests/linux/Dockerfile, copies the files that git
knows into a container, runs ./configure && make there, and then runs
every COMMAND (a bash command line) in the build directory.  Without
COMMAND it runs the smoke test; the word "smoke" stands for it among
other commands.

  --out DIR   copy the directory $OUT of the container (build log, smoke
              test results, files that the commands write there) to DIR,
              which must not exist
  -h, --help  show this help

See "Linux container" in tests/README.md.
EOF
}

# ---------------------------------------------------------------------------
# Inside the container
# ---------------------------------------------------------------------------

# The smoke test.  The game writes its text in the character set of the
# terminal: smoke_birth runs it in a UTF-8 terminal (the default of
# ptyrun.py), where the output must be valid UTF-8 (--strict), and
# smoke_save in a KOI8-R terminal.

# A new character (tests/birth-keys.txt).  On the way the game parses
# lib/edit/*.txt and writes the data caches lib/data/*.raw.
smoke_birth() {
	mkdir -p "$OUT/smoke" &&
	tests/ptyrun.py --strict \
		--keys-file tests/birth-keys.txt --timeout 60 \
		--expect 'Провалы Ангбэнда' --expect 'Сохранение... сделано.' \
		--expect '▒▒▒▒▒' \
		--raw-out "$OUT/smoke/birth.out" \
		--screen-out "$OUT/smoke/birth.screens" \
		--keep-lib "$OUT/smoke/birth-lib" -- -mgcu -n -uTest
}

# The data caches of that run against tests/ref-raw/.
smoke_raw() {
	tests/compare-raw.sh "$OUT/smoke/birth-lib/data"
}

# The reference savefile loads.  The game looks for lib/save/<uid>.Test,
# and the container runs as root, so the copy is named 0.Test.  The keys
# open the character sheet and the name prompt (see "The savefile" in
# tests/README.md).  The walls of the town are the KOI8-R byte 0x91 here.
smoke_save() {
	local lib=$OUT/smoke/save-lib
	mkdir -p "$OUT/smoke" &&
	cp -R lib "$lib" &&
	cp tests/ref-save/501.Test "$lib/save/$(id -u).Test" &&
	tests/ptyrun.py --lib "$lib" --locale ru_RU.KOI8-R --encoding koi8-r \
		--keys '\p{3}\s' --keys C --keys c --keys '\e' --keys '\e' \
		--keys '^x' --keys '\p{2}\e' --timeout 60 \
		--expect 'Введите имя для вашего героя: Test' \
		--expect 'Класс  Маг' --expect '▒▒▒▒▒' \
		--raw-out "$OUT/smoke/save.out" \
		--screen-out "$OUT/smoke/save.screens" -- -mgcu -uTest
}

SMOKE=(smoke_birth smoke_raw smoke_save)

# Size, modification time and name of every copied file.
snapshot() {
	(cd /build && xargs -0 stat -c '%s %y %n' <"$FILES")
}

container_run() {
	local count start status cmd i result line
	local -a st cmds summary

	echo "run.sh: $(. /etc/os-release && echo "$PRETTY_NAME")," \
		"$(uname -m), $(gcc --version | head -n 1)," \
		"ncurses $(ncurses6-config --version), $(python3 --version)"

	# The files that git knows, as tests/README.md copies them.  tar keeps
	# the modification times, so configure stays newer than configure.in
	# and every Makefile.in newer than its Makefile.am.
	if [ ! -e /src/.git ]; then
		echo "run.sh: no git repository in /src: the container does" \
			"not see the repository (Colima shares only the" \
			"home directory)" >&2
		return 2
	fi
	if ! (cd /src &&
		git -c safe.directory=/src ls-files -z --cached --others \
			--exclude-standard) >"$FILES"; then
		echo "run.sh: git ls-files failed in /src" >&2
		return 2
	fi
	mkdir -p /build &&
	(cd /src && tar --null -T "$FILES" -cf -) |
		tar -xpf - --no-same-owner -C /build
	st=("${PIPESTATUS[@]}")
	if [ "${st[*]}" != "0 0" ]; then
		echo "run.sh: copying the files to /build failed" >&2
		return 2
	fi
	count=$(tr -cd '\0' <"$FILES" | wc -c)
	echo "run.sh: copied $count files from /src to /build"
	snapshot >/tmp/before

	echo "run.sh: ./configure && make in /build (log: \$OUT/build.log)"
	start=$SECONDS
	cd /build || return 2
	{ ./configure && make; } >"$OUT/build.log" 2>&1 3>&-
	status=$?
	if [ "$status" != 0 ]; then
		tail -n 40 "$OUT/build.log"
		echo "run.sh: the build failed (status $status), see the" \
			"end of the log above" >&2
		return 2
	fi
	snapshot >/tmp/after
	if ! diff /tmp/before /tmp/after >/tmp/changed; then
		cat /tmp/changed
		echo "run.sh: the build changed copied files (above);" \
			"make must not remake the files of autoconf and" \
			"automake, see \$OUT/build.log" >&2
		return 2
	fi
	echo "run.sh: build OK in $((SECONDS - start)) s," \
		"$(grep -c ': warning: ' "$OUT/build.log")" \
		"compiler warnings; no copied file changed"

	# The list of the copied files, for the commands: the check "install"
	# of tests/run-all.sh copies the tree again, and /build has no .git.
	export ANGBAND_TREE_FILES=$FILES

	[ $# -gt 0 ] || set -- smoke
	cmds=()
	for cmd in "$@"; do
		if [ "$cmd" = smoke ]; then
			cmds+=("${SMOKE[@]}")
		else
			cmds+=("$cmd")
		fi
	done

	summary=()
	status=0
	i=0
	for cmd in "${cmds[@]}"; do
		i=$((i + 1))
		echo
		echo "run.sh: [$i/${#cmds[@]}] $cmd"
		start=$SECONDS
		(cd /build && eval "$cmd") 3>&-
		result=$?
		if [ "$result" = 0 ]; then
			result=ok
		else
			result="FAILED ($result)"
			status=1
		fi
		# Only the first line of a command that has several.
		line=${cmd%%$'\n'*}
		[ "$line" = "$cmd" ] || line="$line ..."
		summary+=("$(printf '%-11s %4d s  %s' "$result" \
			$((SECONDS - start)) "$line")")
	done

	echo
	echo "run.sh: summary"
	printf '  %s\n' "${summary[@]}"
	if [ "$status" = 0 ]; then
		echo "run.sh: OK: build and ${#cmds[@]} command(s) passed"
	else
		echo "run.sh: FAIL: some command failed"
	fi
	return "$status"
}

container_main() {
	local tar_out= status

	if [ "${ANGBAND_TEST_CONTAINER-}" != 1 ]; then
		echo "run.sh: --in-container works only in the container" \
			"that run.sh starts" >&2
		return 2
	fi
	# The whole log goes to one stream, in order: to stdout, or with
	# --tar-out to stderr, because then stdout carries a tar of $OUT.
	if [ "${1-}" = --tar-out ]; then
		tar_out=1
		shift
		exec 3>&1 1>&2
	else
		exec 2>&1
	fi
	[ "${1-}" = -- ] && shift

	export OUT=/out
	FILES=/tmp/files
	mkdir -p "$OUT"
	container_run "$@"
	status=$?
	if [ -n "$tar_out" ]; then
		tar -C "$OUT" -cf - . >&3 || status=2
	fi
	return "$status"
}

# ---------------------------------------------------------------------------
# On the host
# ---------------------------------------------------------------------------

host_main() {
	local here repo out= build_log status start
	local -a run st

	while [ $# -gt 0 ]; do
		case $1 in
		-h | --help)
			usage
			return 0
			;;
		--out)
			if [ $# -lt 2 ]; then
				usage >&2
				return 2
			fi
			out=$2
			shift 2
			;;
		--out=*)
			out=${1#--out=}
			shift
			;;
		--)
			shift
			break
			;;
		-*)
			echo "run.sh: unknown option $1" >&2
			usage >&2
			return 2
			;;
		*)
			break
			;;
		esac
	done

	if [ -n "$out" ] && { [ -e "$out" ] || [ -L "$out" ]; }; then
		echo "run.sh: --out $out already exists" >&2
		return 2
	fi
	if ! command -v docker >/dev/null 2>&1; then
		echo "run.sh: docker not found" >&2
		return 2
	fi

	here=$(cd "$(dirname "$0")" && pwd) || return 2
	repo=$(cd "$here/../.." && pwd) || return 2
	start=$SECONDS

	echo "run.sh: building the image $IMAGE (docker build; the first" \
		"time it downloads Debian packages, a few minutes)"
	if ! build_log=$(docker build -t "$IMAGE" "$here" 2>&1); then
		printf '%s\n' "$build_log" >&2
		echo "run.sh: docker build failed" >&2
		return 2
	fi

	# --init: tini as PID 1; with TINI_KILL_PROCESS_GROUP it passes Ctrl-C
	# (SIGINT from docker) to all the processes, not only to bash.
	run=(docker run --rm --init --env TINI_KILL_PROCESS_GROUP=1
		--network none
		--mount "type=bind,source=$repo,target=/src,readonly"
		"$IMAGE" bash /src/tests/linux/run.sh --in-container)
	if [ -n "$out" ]; then
		mkdir -- "$out" || return 2
		"${run[@]}" --tar-out -- "$@" | tar -xf - -C "$out"
		st=("${PIPESTATUS[@]}")
		status=${st[0]}
		if [ "${st[1]}" != 0 ]; then
			echo "run.sh: could not unpack the results into" \
				"$out" >&2
		else
			echo "run.sh: results in $out"
		fi
	else
		"${run[@]}" -- "$@"
		status=$?
	fi

	case $status in
	0 | 1 | 2) ;;
	127)
		echo "run.sh: the container cannot run" \
			"/src/tests/linux/run.sh: it does not see the" \
			"repository $repo (Colima shares only the home" \
			"directory)" >&2
		status=2
		;;
	130 | 143)
		echo "run.sh: interrupted" >&2
		status=2
		;;
	*)
		echo "run.sh: docker run failed (status $status)" >&2
		status=2
		;;
	esac
	echo "run.sh: finished in $((SECONDS - start)) s, exit status $status"
	return "$status"
}

if [ "${1-}" = --in-container ]; then
	shift
	container_main "$@"
else
	host_main "$@"
fi
