#!/usr/bin/env bash
#
# Make every file of a release from one git revision (task T9.4): the
# source tarball, the recipes to publish (the AUR PKGBUILD and .SRCINFO,
# the Homebrew formula, the Fedora spec file) and all the packages (the
# macOS .pkg, the two Ubuntu .deb, the two Fedora .rpm and the .src.rpm),
# with the address of the release, the home page and the maintainer
# given here, and SHA256SUMS.  See "The release script" in BUILDING.md,
# and PUBLISHING.md for what to do with the files.
#
# Usage: packaging/release/make-release.sh [options]
#
#   --url-base URL     the tarball is published as URL/<version>/<tarball>
#                      (default https://example.invalid/angband-ru/releases)
#   --homepage URL     the home page of the game
#                      (default https://example.invalid/angband-ru)
#   --maintainer "NAME <ADDRESS>"
#                      the maintainer of the packages (default
#                      "angband-ru packagers <angband-ru@example.invalid>")
#   --rev REV          the git revision (default HEAD)
#   --outdir DIR       write into DIR (default: dist/ of the repository)
#   --only STEPS       run only these steps (a list separated by commas)
#   --skip STEPS       do not run these steps
#   --skip-packages    the same as --skip packages
#   --force            run the chosen steps again even if they are done
#   --status           show the state of every step and do nothing else
#   -h, --help         this text
#
# The steps, in this order (the build of the architecture of the Docker
# machine comes before the emulated one):
#
#   tarball      packaging/release/make-tarball.sh: DIR/angband-ru-
#                <version>.tar.gz
#   render       packaging/release/render.sh: DIR/release/aur/PKGBUILD and
#                .SRCINFO, DIR/release/homebrew-tap/Formula/angband-ru.rb,
#                DIR/release/fedora/angband-ru.spec (needs the tarball)
#   pkg          packaging/macos/build-pkg.sh: DIR/angband-ru-<version>-
#                macos-arm64.pkg (only on macOS on Apple silicon)
#   deb-arm64, deb-amd64
#                packaging/ubuntu/build-deb.sh --maintainer: DIR/angband-ru_
#                <version>-<revision>_<arch>.deb
#   rpm-aarch64, rpm-x86_64
#                packaging/fedora/build-rpm.sh with the tarball, the
#                rendered spec file and --maintainer: DIR/angband-ru-
#                <rpm version>-<release>.fc44.<arch>.rpm, and the .src.rpm
#                from the native build (needs the tarball and render)
#   sums         DIR/SHA256SUMS: the SHA-256 of the tarball and of the
#                packages of this release, as sha256sum prints them
#
# STEPS may also name the groups deb, rpm and packages (pkg, deb, rpm).
#
# Every step builds from the same revision: the .pkg and the .deb from
# its files (git archive), the recipes and the .rpm from its tarball.
# Changes that are not committed are not in the release.  The templates
# in git keep their placeholders; the values given here go only into the
# files in DIR.  Without options the values are the placeholders
# (example.invalid): such files are for tests, not for publishing.
#
# The steps can be run one by one, and a release can be resumed: the
# script keeps the state in DIR/.release/state.  A step is done when it
# ran for the same inputs (the revision, the values above that its files
# depend on) and its files are still there with the same SHA-256; then
# it is not run again (--force runs it again).  So after a failure (the
# emulated builds fail now and then under the qemu of Colima) the same
# command goes on with the step that failed.  A step that runs removes
# its old files first.  The output of every step is also in
# DIR/.release/logs/STEP.log, and the logs that the build scripts keep
# are in DIR/.release/keep/STEP/.  At the end the script lists every
# step and its state, and the files to upload.
#
# Exit status: 0 the chosen steps are done, 1 a step failed, 2 a usage
# error.

NAME=angband-ru
PH_URL_BASE=https://example.invalid/angband-ru/releases
PH_HOMEPAGE=https://example.invalid/angband-ru
PH_MAINTAINER="angband-ru packagers <angband-ru@example.invalid>"
STEPS="tarball render pkg deb-arm64 deb-amd64 rpm-aarch64 rpm-x86_64 sums"

say() { echo "make-release: $*"; }
usage_error() {
	echo "make-release: $*" >&2
	exit 2
}
die() {
	echo "make-release: $*" >&2
	exit 1
}

sha256() {
	{ shasum -a 256 "$1" 2>/dev/null || sha256sum "$1"; } | awk '{ print $1 }'
}

# sha256_in: the SHA-256 of the standard input.
sha256_in() {
	{ shasum -a 256 2>/dev/null || sha256sum; } | awk '{ print $1 }'
}

# ---------------------------------------------------------------------------
# The state: one line for every step that is done,
#   STEP <tab> KEY <tab> FILE=SHA256 FILE=SHA256 ...
# with the files relative to DIR.
# ---------------------------------------------------------------------------

state_line() {
	[ -f "$state" ] && awk -F'\t' -v s="$1" '$1 == s' "$state"
}

state_del() {
	[ -f "$state" ] || return 0
	awk -F'\t' -v s="$1" '$1 != s' "$state" >"$state.new" &&
		mv -f "$state.new" "$state"
}

# state_set STEP KEY FILE...: STEP is done for KEY, with these files.
state_set() {
	local step=$1 key=$2 f list=
	shift 2
	for f in "$@"; do
		list="$list${list:+ }$f=$(sha256 "$outdir/$f")"
	done
	state_del "$step"
	printf '%s\t%s\t%s\n' "$step" "$key" "$list" >>"$state"
}

# key_of STEP: what the files of STEP depend on, as a hash.
key_of() {
	case $1 in
	tarball | pkg) printf '%s\n' "$1" "$commit" ;;
	deb-*) printf '%s\n' "$1" "$commit" "$opt_maintainer" ;;
	render | rpm-*)
		printf '%s\n' "$1" "$commit" "$opt_url_base" "$opt_homepage" \
			"$opt_maintainer"
		;;
	esac | sha256_in
}

# step_state STEP: done (for the inputs of now, with its files), stale
# (done for other inputs, or a file is gone or changed) or none.
step_state() {
	local line f
	line=$(state_line "$1")
	[ -n "$line" ] || { echo none; return; }
	[ "$(printf '%s\n' "$line" | cut -f2)" = "$(key_of "$1")" ] ||
		{ echo stale; return; }
	for f in $(printf '%s\n' "$line" | cut -f3); do
		[ -f "$outdir/${f%=*}" ] &&
			[ "$(sha256 "$outdir/${f%=*}")" = "${f##*=}" ] ||
			{ echo stale; return; }
	done
	echo done
}

# files_of STEP: the files of STEP in the state (relative to DIR).
files_of() {
	local f
	for f in $(state_line "$1" | cut -f3); do
		echo "${f%=*}"
	done
}

# ---------------------------------------------------------------------------
# The steps
# ---------------------------------------------------------------------------

# run_logged STEP COMMAND...: COMMAND, its output also in the log of
# STEP.
run_logged() {
	local log=$work/logs/$1.log
	shift
	{
		echo "== $(date '+%Y-%m-%d %H:%M:%S') $*"
	} >"$log"
	"$@" 2>&1 | tee -a "$log"
	return "${PIPESTATUS[0]}"
}

# docker_native: the architecture of the Docker machine, arm64 or amd64.
docker_native() {
	local a
	a=$(docker info --format '{{.Architecture}}' 2>/dev/null) || return 1
	case $a in
	aarch64 | arm64) echo arm64 ;;
	x86_64 | amd64) echo amd64 ;;
	*) echo "$a" ;;
	esac
}

step_tarball() {
	run_logged tarball "$top/packaging/release/make-tarball.sh" \
		--rev "$commit" --outdir "$outdir" || return 1
	[ -f "$outdir/$tarname" ] || { say "no $tarname was written"; return 1; }
	state_set tarball "$(key_of tarball)" "$tarname"
}

step_render() {
	local files="release/aur/PKGBUILD release/aur/.SRCINFO
		release/homebrew-tap/Formula/$NAME.rb release/fedora/$NAME.spec" f
	# shellcheck disable=SC2086
	for f in $files; do rm -f "${outdir:?}/$f"; done
	run_logged render "$top/packaging/release/render.sh" \
		--tarball "$outdir/$tarname" --url-base "$opt_url_base" \
		--homepage "$opt_homepage" --maintainer "$opt_maintainer" \
		--outdir "$outdir/release" || return 1
	# shellcheck disable=SC2086
	state_set render "$(key_of render)" $files
}

step_pkg() {
	local pkg=$NAME-$version-macos-arm64.pkg
	rm -f "${outdir:?}/$pkg"
	run_logged pkg "$top/packaging/macos/build-pkg.sh" --rev "$commit" \
		--output "$outdir/$pkg" || return 1
	[ -f "$outdir/$pkg" ] || { say "no $pkg was written"; return 1; }
	state_set pkg "$(key_of pkg)" "$pkg"
}

# step_deb ARCH
step_deb() {
	local arch=$1 out=$work/out/deb-$1 keep=$work/keep/deb-$1 deb
	rm -f "${outdir:?}/${NAME}_${debver}_$arch.deb"
	rm -rf "${out:?}" "${keep:?}"
	mkdir -p "$out" || return 1
	run_logged "deb-$arch" "$top/packaging/ubuntu/build-deb.sh" --arch "$arch" \
		--rev "$commit" --maintainer "$opt_maintainer" --outdir "$out" \
		--keep "$keep" || return 1
	deb=${NAME}_${debver}_$arch.deb
	[ -f "$out/$deb" ] || { say "no $deb was written"; return 1; }
	mv -f "$out/$deb" "$outdir/$deb" || return 1
	rm -rf "${out:?}"
	state_set "deb-$arch" "$(key_of "deb-$arch")" "$deb"
}

# step_rpm ARCH: the packages of ARCH, and the source package if ARCH is
# the native one.  The emulated build compares its results of configure
# with those of the native build, if that is done.
step_rpm() {
	local arch=$1 out=$work/out/rpm-$1 keep=$work/keep/rpm-$1 f n=0
	local native ref nkeep
	local -a refopt files
	native=$(docker_native) || { say "docker does not run"; return 1; }
	case $native in
	arm64) native=aarch64 ;;
	amd64) native=x86_64 ;;
	esac
	# The old packages of this version (the release part of the name comes
	# from the spec file and the Fedora of the build).
	rm -f "${outdir:?}/$NAME-${version//-/_}"-*."$arch".rpm
	[ "$arch" != "$native" ] ||
		rm -f "${outdir:?}/$NAME-${version//-/_}"-*.src.rpm
	rm -rf "${out:?}" "${keep:?}"
	mkdir -p "$out" || return 1
	refopt=()
	if [ "$arch" != "$native" ]; then
		nkeep=$work/keep/rpm-$native
		ref=$nkeep/configure-$native.txt
		if [ "$(step_state "rpm-$native")" = done ] && [ -s "$ref" ]; then
			refopt=(--configure-ref "$ref")
		else
			say "rpm-$arch: the native build (rpm-$native) is not done, so" \
				"there are no results of configure to compare with"
		fi
	fi
	run_logged "rpm-$arch" "$top/packaging/fedora/build-rpm.sh" --arch "$arch" \
		--tarball "$outdir/$tarname" --spec "$outdir/release/fedora/$NAME.spec" \
		--maintainer "$opt_maintainer" --outdir "$out" --keep "$keep" \
		"${refopt[@]}" || return 1
	files=()
	for f in "$out/$NAME"-*."$arch".rpm; do
		[ -f "$f" ] || continue
		mv -f "$f" "$outdir/" && files+=("${f##*/}") && n=$((n + 1)) || return 1
	done
	[ "$n" = 1 ] || { say "rpm-$arch: $n packages for $arch, not 1"; return 1; }
	if [ "$arch" = "$native" ]; then
		for f in "$out/$NAME"-*.src.rpm; do
			[ -f "$f" ] || { say "rpm-$arch: no source package"; return 1; }
			mv -f "$f" "$outdir/" && files+=("${f##*/}") || return 1
		done
	fi
	rm -rf "${out:?}"
	state_set "rpm-$arch" "$(key_of "rpm-$arch")" "${files[@]}"
}

# step_sums: DIR/SHA256SUMS, for the files of the steps that are done
# (all but render, whose files are not uploaded with the release).
step_sums() {
	local s f list= missing= stale=
	for s in tarball pkg deb-arm64 deb-amd64 rpm-aarch64 rpm-x86_64; do
		if [ "$(step_state "$s")" = done ]; then
			list="$list $(files_of "$s" | tr '\n' ' ')"
		else
			missing="$missing $s"
		fi
	done
	rm -f "${outdir:?}/SHA256SUMS"
	# shellcheck disable=SC2086
	for f in $(printf '%s\n' $list | LC_ALL=C sort); do
		echo "$(sha256 "$outdir/$f")  $f"
	done >"$outdir/SHA256SUMS.tmp" && mv -f "$outdir/SHA256SUMS.tmp" \
		"$outdir/SHA256SUMS" || return 1
	sed 's/^/make-release:   /' "$outdir/SHA256SUMS"
	[ -z "$missing" ] ||
		say "SHA256SUMS: not listed, the steps are not done:$missing"
	# The files of packages in DIR that are not of this release.
	for f in "$outdir/$NAME"-*.tar.gz "$outdir/$NAME"-*.pkg \
		"$outdir/$NAME"_*.deb "$outdir/$NAME"-*.rpm; do
		[ -f "$f" ] || continue
		case " $list " in
		*" ${f##*/} "*) ;;
		*) stale="$stale ${f##*/}" ;;
		esac
	done
	[ -z "$stale" ] || say "note: not of this release (stale, not in" \
		"SHA256SUMS), delete them:$stale"
	say "wrote $outdir/SHA256SUMS"
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

# expand LIST: the steps of a list of steps and groups.
expand() {
	local w out=
	for w in $(printf '%s\n' "$1" | tr ',' ' '); do
		case $w in
		deb) out="$out deb-arm64 deb-amd64" ;;
		rpm) out="$out rpm-aarch64 rpm-x86_64" ;;
		packages) out="$out pkg deb-arm64 deb-amd64 rpm-aarch64 rpm-x86_64" ;;
		*)
			case " $STEPS " in
			*" $w "*) out="$out $w" ;;
			*) usage_error "no step $w (steps: $STEPS; groups: deb rpm packages)" ;;
			esac
			;;
		esac
	done
	echo "$out"
}

main() {
	local s st order chosen ran= failed= start t line
	opt_url_base=$PH_URL_BASE
	opt_homepage=$PH_HOMEPAGE
	opt_maintainer=$PH_MAINTAINER
	opt_rev=HEAD
	opt_outdir=
	opt_only=
	opt_skip=
	opt_force=
	opt_status=
	while [ $# -gt 0 ]; do
		case $1 in
		-h | --help)
			sed -n '/^# Usage:/,/^#   -h/p' "$0" | sed 's/^# \{0,1\}//'
			exit 0
			;;
		--url-base | --homepage | --maintainer | --rev | --outdir | --only | --skip)
			[ $# -ge 2 ] || usage_error "$1 needs an argument"
			case $1 in
			--url-base) opt_url_base=$2 ;;
			--homepage) opt_homepage=$2 ;;
			--maintainer) opt_maintainer=$2 ;;
			--rev) opt_rev=$2 ;;
			--outdir) opt_outdir=$2 ;;
			--only) opt_only="$opt_only,$2" ;;
			--skip) opt_skip="$opt_skip,$2" ;;
			esac
			shift
			;;
		--url-base=*) opt_url_base=${1#--url-base=} ;;
		--homepage=*) opt_homepage=${1#--homepage=} ;;
		--maintainer=*) opt_maintainer=${1#--maintainer=} ;;
		--rev=*) opt_rev=${1#--rev=} ;;
		--outdir=*) opt_outdir=${1#--outdir=} ;;
		--only=*) opt_only="$opt_only,${1#--only=}" ;;
		--skip=*) opt_skip="$opt_skip,${1#--skip=}" ;;
		--skip-packages) opt_skip="$opt_skip,packages" ;;
		--force) opt_force=1 ;;
		--status) opt_status=1 ;;
		*) usage_error "unknown argument $1 (see --help)" ;;
		esac
		shift
	done
	opt_url_base=${opt_url_base%/}
	# The values are checked again by render.sh, build-deb.sh and
	# build-rpm.sh; here only what the state needs.
	case "$opt_url_base$opt_homepage$opt_maintainer" in
	*[[:cntrl:]]*) usage_error "control characters in the values" ;;
	esac
	case $opt_maintainer in
	*[\"\'\$\`\\%]*)
		usage_error "--maintainer: no quotes, %, \$, \` or \\: $opt_maintainer" ;;
	?*" <"?*@?*">") ;;
	*) usage_error "--maintainer must be \"NAME <ADDRESS>\": $opt_maintainer" ;;
	esac

	# The steps to run, in the order of STEPS.
	chosen=$(expand "${opt_only#,}") || exit 2
	[ -n "$opt_only" ] || chosen=$STEPS
	skip=$(expand "${opt_skip#,}") || exit 2
	order=
	for s in $STEPS; do
		case " $chosen " in *" $s "*) ;; *) continue ;; esac
		case " $skip " in *" $s "*) continue ;; esac
		order="$order $s"
	done

	here=$(cd "$(dirname "$0")" && pwd) || exit 1
	top=$(cd "$here/../.." && pwd) || exit 1
	git -C "$top" rev-parse --git-dir >/dev/null 2>&1 ||
		die "$top is not a git repository"
	commit=$(git -C "$top" rev-parse --verify --quiet "$opt_rev^{commit}") ||
		die "no git revision $opt_rev"
	version=$(git -C "$top" show "$commit:src/defines.h" |
		sed -n 's/^#define VERSION_LABEL[[:space:]]*"\([^"]*\)".*/\1/p')
	[ -n "$version" ] || die "no VERSION_LABEL in src/defines.h of $opt_rev"
	debver=$(git -C "$top" show "$commit:packaging/ubuntu/changelog" |
		sed -n '1s/^[^ ]* (\([^)]*\)).*/\1/p')
	[ -n "$debver" ] || die "no version in packaging/ubuntu/changelog of $opt_rev"
	tarname=$NAME-$version.tar.gz
	outdir=${opt_outdir:-$top/dist}
	mkdir -p "$outdir" || exit 1
	outdir=$(cd "$outdir" && pwd) || exit 1
	work=$outdir/.release
	state=$work/state
	mkdir -p "$work/logs" "$work/keep" "$work/out" || exit 1

	say "release $version of $opt_rev (${commit:0:12}), into $outdir"
	say "  the tarball as $opt_url_base/$version/$tarname"
	say "  home page $opt_homepage"
	say "  maintainer $opt_maintainer"
	case "$opt_url_base $opt_homepage $opt_maintainer" in
	*example.invalid*)
		say "note: placeholders (example.invalid): the files are for tests," \
			"not for publishing" ;;
	esac
	if [ -n "$(git -C "$top" status --porcelain --untracked-files=no)" ]; then
		say "note: the working tree has changes that are not committed;" \
			"the release is made from ${commit:0:12} without them"
	fi

	if [ -n "$opt_status" ]; then
		for s in $STEPS; do
			[ "$s" = sums ] && continue
			printf 'make-release:   %-12s %s\n' "$s" "$(step_state "$s")"
			[ "$(step_state "$s")" = done ] &&
				files_of "$s" | sed 's/^/make-release:                  /'
		done
		exit 0
	fi
	[ -n "$order" ] || usage_error "no step to run"

	# What the steps that will run need.
	for s in $order; do
		[ "$s" = sums ] && continue
		[ -z "$opt_force" ] && [ "$(step_state "$s")" = done ] && continue
		case $s in
		pkg)
			[ "$(uname -s) $(uname -m)" = "Darwin arm64" ] ||
				die "the step pkg runs only on macOS on Apple silicon" \
					"(--skip pkg)"
			;;
		*)
			command -v docker >/dev/null 2>&1 || die "docker not found"
			docker info >/dev/null 2>&1 ||
				die "docker does not run (colima start?)"
			;;
		esac
	done
	# The build of the architecture of the Docker machine first: the
	# emulated RPM build compares its results of configure with it.
	case "$(docker_native 2>/dev/null)" in
	amd64)
		order=$(printf '%s\n' "$order" |
			sed -e 's/deb-arm64 deb-amd64/deb-amd64 deb-arm64/' \
				-e 's/rpm-aarch64 rpm-x86_64/rpm-x86_64 rpm-aarch64/')
		;;
	esac

	trap 'echo; say "interrupted${current:+ in the step $current}; run the" \
		"same command again to go on"; exit 1' INT TERM
	start=$SECONDS
	for s in $order; do
		if [ "$s" != sums ] && [ -z "$opt_force" ] &&
			[ "$(step_state "$s")" = done ]; then
			say "== $s: done before for these inputs, kept (--force runs it again)"
			ran="$ran $s=kept"
			continue
		fi
		case $s in
		render | rpm-*)
			[ "$(step_state tarball)" = done ] ||
				{ say "== $s: needs the step tarball"; failed=$s; break; }
			;;
		esac
		case $s in
		rpm-*)
			[ "$(step_state render)" = done ] ||
				{ say "== $s: needs the step render"; failed=$s; break; }
			;;
		esac
		say "== $s (log: $work/logs/$s.log)"
		current=$s
		t=$SECONDS
		state_del "$s"
		case $s in
		tarball) step_tarball ;;
		render) step_render ;;
		pkg) step_pkg ;;
		deb-*) step_deb "${s#deb-}" ;;
		rpm-*) step_rpm "${s#rpm-}" ;;
		sums) step_sums ;;
		esac
		st=$?
		current=
		if [ "$st" != 0 ]; then
			say "== $s: FAILED after $((SECONDS - t)) s (log: $work/logs/$s.log)"
			failed=$s
			break
		fi
		say "== $s: done in $((SECONDS - t)) s"
		ran="$ran $s=built"
	done

	echo
	say "summary ($((SECONDS - start)) s):"
	for s in $STEPS; do
		case " $ran " in
		*" $s=built "*) st="built now" ;;
		*" $s=kept "*) st="done before, kept" ;;
		*)
			if [ "$s" = "$failed" ]; then
				st=FAILED
			elif [ "$s" != sums ] && [ "$(step_state "$s")" = done ]; then
				st="done before, not chosen"
			else
				case " $order " in
				*" $s "*) st="not run (a step before failed)" ;;
				*) st="not chosen ($(step_state "$s"))" ;;
				esac
				[ "$s" != sums ] || [ "$st" = "not run (a step before failed)" ] ||
					st="not chosen"
			fi
			;;
		esac
		printf 'make-release:   %-12s %s\n' "$s" "$st"
	done
	if [ -n "$failed" ]; then
		say "the step $failed failed; run the same command again to go on" \
			"(the steps that are done are kept)"
		exit 1
	fi
	line=
	for s in $STEPS; do
		[ "$s" = sums ] && continue
		[ "$(step_state "$s")" = done ] || line="$line $s"
	done
	if [ -n "$line" ]; then
		say "the release is not complete; steps not done:$line"
	else
		say "the release is complete.  Upload to the release (see PUBLISHING.md):"
		for s in tarball pkg deb-arm64 deb-amd64 rpm-aarch64 rpm-x86_64; do
			files_of "$s"
		done | LC_ALL=C sort | sed "s|^|make-release:   $outdir/|"
		say "  $outdir/SHA256SUMS"
		say "and publish the recipes in $outdir/release/ (aur/, homebrew-tap/)"
	fi
	case "$opt_url_base $opt_homepage $opt_maintainer" in
	*example.invalid*)
		say "note: placeholders (example.invalid): not for publishing" ;;
	esac
	exit 0
}

main "$@"
