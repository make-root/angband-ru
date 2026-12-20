#!/usr/bin/env bash
#
# Build the Fedora packages of the game (task T9.1) from the release
# tarball: dist/angband-ru-<rpm version>-<release>.fc44.aarch64.rpm and
# .x86_64.rpm, and the source package .src.rpm, for Fedora 44 and newer.
# They install the program /usr/bin/angband-ru, the lib folder
# /usr/share/angband-ru/lib, the documents in /usr/share/doc/angband-ru
# and the license in /usr/share/licenses/angband-ru.  See "The Fedora
# packages" in BUILDING.md.
#
# Usage: packaging/fedora/build-rpm.sh [options]
#
#   --arch ARCH      build only for ARCH, aarch64 or x86_64 (default: both)
#   --rev REV        make the tarball of this git revision (default HEAD)
#   --tarball FILE   build from this release tarball instead
#                    (angband-ru-<version>.tar.gz)
#   --spec FILE      build with this spec file instead of the one in the
#                    tarball: the spec rendered by packaging/release/
#                    render.sh (fedora/angband-ru.spec), with the address
#                    of the release in Source0 and URL and the maintainer
#                    in the changelog; it must be the spec of the tarball
#                    but for these lines
#   --maintainer "NAME <ADDRESS>"
#                    the Packager of the packages (default "angband-ru
#                    packagers <angband-ru@example.invalid>", a
#                    placeholder)
#   --fedora N       build on Fedora N (default 44, the older of the two
#                    releases that Fedora supports)
#   --outdir DIR     write the tarball and the packages into DIR (default:
#                    dist/ of the repository)
#   --keep DIR       keep the logs and the debuginfo packages in DIR (must
#                    not exist): for every architecture build-ARCH.log
#                    (rpmbuild), rpmlint-ARCH.txt, configure-ARCH.txt (the
#                    results of configure) and debug-ARCH/
#   --configure-ref FILE
#                    for an emulated build without the native one in the
#                    same run: compare its results of configure with FILE,
#                    a configure-ARCH.txt of --keep of a native build
#   -h, --help       this text
#
# Without --tarball the script first makes the release tarball of REV
# with packaging/release/make-tarball.sh, in the same directory as the
# packages (dist/angband-ru-<version>.tar.gz, the same bytes every
# time).  The spec file is the one in the tarball,
# packaging/fedora/angband-ru.spec (or its rendered copy, --spec), so
# the packages are made only from the tarball; changes that are not
# committed are not in them.
#
# Docker must run (on macOS Colima is enough), with the containerd image
# store (the default of Docker 29).  For every architecture the script
# builds the image angband-ru-rpm:fN-ARCH from packaging/fedora/
# Dockerfile (Fedora N with rpm-build and rpmlint, FROM the fedora:N of
# ARCH by its digest) and runs the build in a container of it, without
# the network.  A foreign architecture (x86_64 on Apple silicon) runs
# through the qemu emulation that Colima and Docker Desktop register.
# The container gets the tarball and this script on its standard input
# and gives the packages and the logs back on its standard output (a tar
# stream); nothing is mounted.  The native architecture is built first:
# the emulated build must find the same results of configure (see
# container_build), and is tried again if not.
#
# In the container: rpmbuild -ba with the spec of the tarball (the
# Fedora compiler flags, %configure --enable-user-dirs, make, make
# install; find-debuginfo strips the program), the Packager of
# --maintainer, then rpmlint on the spec file and the packages; the
# build fails on an rpmlint error.  The source package is taken from the first
# architecture built; the debuginfo and debugsource packages that
# rpmbuild makes are kept only with --keep.
#
# Exit status: 0 all packages were written, 1 an error.

NAME=angband-ru
IMAGE=angband-ru-rpm
ARCHES="aarch64 x86_64"
FEDORA=44
PACKAGER="angband-ru packagers <angband-ru@example.invalid>"

say() { echo "build-rpm: $*"; }
die() {
	echo "build-rpm: $*" >&2
	exit 1
}

usage() {
	sed -n '/^# Usage:/,/^#   -h/p' "$0" | sed 's/^# \{0,1\}//'
}

# ---------------------------------------------------------------------------
# Inside the container
# ---------------------------------------------------------------------------

# container_build ARCH HOW: build the packages for ARCH from the tarball
# in /work/in into /work/out; HOW is native or emulated.  The log of
# rpmbuild goes to /work/out/build.log.
container_build() {
	local arch=$1 how=$2 tries=3
	local in=/work/in out=/work/out top=/work/rpmbuild log=/work/out/build.log
	local tarball base label rpmver spec src0 try st warnings f n gnutar=yes
	local -a defs

	[ "$(uname -m)" = "$arch" ] && [ "$(rpm --eval %_arch)" = "$arch" ] ||
		die "the container is $(uname -m), not $arch"
	say "$(. /etc/os-release && echo "$PRETTY_NAME"), $(uname -m)," \
		"$(gcc --version | head -n 1), $(rpm --version)"
	mkdir -p "$out" "$top/SOURCES" "$top/SPECS" || exit 1
	umask 022

	# The tarball and its spec file.
	tarball=$(cd "$in" && ls -- "$NAME"-*.tar.gz 2>/dev/null)
	[ -n "$tarball" ] && [ "$(echo "$tarball" | wc -l)" = 1 ] ||
		die "no tarball $NAME-*.tar.gz came in"
	base=${tarball%.tar.gz}
	cp "$in/$tarball" "$top/SOURCES/" || exit 1
	spec=$top/SPECS/$NAME.spec
	if [ -f "$in/$NAME.spec" ]; then
		say "the spec file of --spec (checked on the host against the tarball)"
		cp "$in/$NAME.spec" "$spec" || exit 1
	else
		tar -xzOf "$in/$tarball" "$base/packaging/fedora/$NAME.spec" >"$spec" ||
			die "$tarball has no $base/packaging/fedora/$NAME.spec"
	fi

	# The version: VERSION_LABEL in src/defines.h (task T6.2) is in the
	# name of the tarball, and the Version of the spec is that with "_"
	# in place of "-".
	label=$(tar -xzOf "$in/$tarball" "$base/src/defines.h" |
		sed -n 's/^#define VERSION_LABEL[[:space:]]*"\([^"]*\)".*/\1/p')
	[ -n "$label" ] || die "no VERSION_LABEL in src/defines.h of the tarball"
	[ "$base" = "$NAME-$label" ] ||
		die "the tarball $tarball is not of the version $label"
	rpmver=$(rpmspec -q --srpm --qf '%{name} %{version}\n' "$spec" 2>>"$log") ||
		die "rpmspec cannot read the spec file"
	[ "$rpmver" = "$NAME ${label//-/_}" ] ||
		die "the spec file is for $rpmver, not $NAME ${label//-/_}"
	src0=$(rpmspec -P "$spec" 2>>"$log" | sed -n 's/^Source0:[[:space:]]*//p')
	[ "${src0##*/}" = "$tarball" ] ||
		die "Source0 of the spec file is $src0, not .../$tarball"

	defs=(--define "_topdir $top" --define "packager $PACKAGER")
	# GNU tar 1.35 of Fedora 44 cannot unpack a file below a directory
	# under the qemu 7.0 of Colima ("Cannot open: Function not
	# implemented", for x86_64 on Apple silicon); bsdtar can.  Then %prep
	# unpacks the tarball with bsdtar: rpmuncompress, a program of its
	# own, runs %__tar, which only a macro file can set for it.
	if ! tar_works; then
		gnutar=no
		say "GNU tar cannot unpack here (emulation?): %prep and rpmlint use bsdtar"
		echo '%__tar /usr/bin/bsdtar' >>"$HOME/.rpmmacros" || exit 1
	fi
	say "rpmbuild -ba $NAME.spec ($NAME ${label//-/_}," \
		"$(rpm --eval '%{?dist}' | sed 's/^\.//'), $arch)"
	say "Source0: $src0"
	say "Packager: $PACKAGER"
	# rpmbuild runs up to three times natively, the second and third time
	# with make -j1 (as in build-deb.sh), and up to six times under
	# emulation, every time with make -j: the qemu 7.0 of Colima crashes
	# about one process in fifty at random (often the compiler), and a
	# build runs hundreds.  A real error fails every time.  Such a crash
	# in a test program of configure does not stop
	# the build but changes what configure finds (once ncursesw without
	# its wide-character functions, once struct tm in sys/time.h).  So
	# when the results of configure of a native build came in
	# (configure-ref.txt, from build-rpm.sh on the host), a build whose
	# results differ counts as failed too.
	[ "$how" = emulated ] && tries=6
	for try in $(seq 1 "$tries"); do
		echo "== build-rpm.sh: rpmbuild, try $try" >>"$log"
		rm -rf "${top:?}/BUILD" "${top:?}/RPMS" "${top:?}/SRPMS"
		if [ "$try" = 1 ] || [ "$how" = emulated ]; then
			rpmbuild -ba "${defs[@]}" "$spec" >>"$log" 2>&1
		else
			rpmbuild -ba "${defs[@]}" --define '_smp_build_ncpus 1' \
				"$spec" >>"$log" 2>&1
		fi
		st=$?
		configure_results "$try" <"$log" >"$out/configure.txt"
		if [ "$st" = 0 ]; then
			if [ ! -f "$in/configure-ref.txt" ]; then
				[ "$how" = native ] ||
					say "no results of configure of a native build to compare" \
						"with (see --configure-ref)"
				break
			fi
			configure_filter <"$in/configure-ref.txt" | diff - "$out/configure.txt" \
				>"$out/configure.diff" && break
			say "rpmbuild made packages, but configure found other things" \
				"than in the native build (< native, > this one; try $try of $tries):"
			sed 's/^/build-rpm:   /' "$out/configure.diff"
		else
			say "rpmbuild failed (try $try of $tries):"
			grep -E 'Error|fault|error:' "$log" | tail -n 3 | sed 's/^/build-rpm:   /'
		fi
		if [ "$try" = "$tries" ]; then
			tail -n 30 "$log" >&2
			die "the build failed"
		fi
	done
	rm -f "$out/configure.diff"
	warnings=$(log_of_try "$try" <"$log" | grep -c ': warning: ')
	say "built; $warnings compiler warnings (see BUILDING.md)"

	# The packages: the binary one, the source one, and the debuginfo and
	# debugsource packages.
	mkdir -p "$out/debug" || exit 1
	n=0
	for f in "$top"/RPMS/*/*.rpm "$top"/SRPMS/*.src.rpm; do
		[ -f "$f" ] || continue
		case ${f##*/} in
		"$NAME"-debuginfo-* | "$NAME"-debugsource-*) cp "$f" "$out/debug/" ;;
		*) cp "$f" "$out/" && n=$((n + 1)) ;;
		esac || exit 1
	done
	[ "$n" = 2 ] || die "rpmbuild made $n packages, not a binary and a source one"
	for f in "$out"/*.rpm; do
		say "${f##*/}: $(wc -c <"$f") bytes"
	done
	f=$(ls "$out"/*."$arch".rpm)
	rpm -qp --requires "$f" | sed 's/^/build-rpm:   Requires: /'
	# Only the program, the lib folder, the documents, the license and
	# the build-id links of the program.
	f=$(rpm -qlp "$f" | grep -v -E -e "^/usr/bin/$NAME\$" \
		-e "^/usr/share/$NAME(/lib(/.*)?)?\$" \
		-e "^/usr/share/doc/$NAME(/(readme|history)\.txt)?\$" \
		-e "^/usr/share/licenses/$NAME(/COPYING\.eng)?\$" \
		-e '^/usr/lib/\.build-id(/.*)?$')
	[ -z "$f" ] || die "the package has other files: $f"

	# rpmlint, with the configuration of Fedora.  It unpacks a package
	# with "rpm2archive - | tar -xz": where GNU tar fails, bsdtar is tar.
	if [ "$gnutar" = yes ]; then
		rpmlint "$spec" "$out"/*.rpm "$out"/debug/*.rpm >"$out/rpmlint.txt" 2>&1
	else
		mkdir -p /work/bsdtar && ln -sf /usr/bin/bsdtar /work/bsdtar/tar &&
			PATH=/work/bsdtar:$PATH rpmlint "$spec" "$out"/*.rpm \
				"$out"/debug/*.rpm >"$out/rpmlint.txt" 2>&1
	fi
	sed 's/^/build-rpm:   rpmlint: /' "$out/rpmlint.txt"
	n=$(sed -n 's/.* \([0-9][0-9]*\) errors, .*/\1/p' "$out/rpmlint.txt" | tail -n 1)
	[ -n "$n" ] || die "no summary line from rpmlint"
	[ "$n" = 0 ] || die "rpmlint found $n errors"
}

# log_of_try TRY: the part of the log (standard input) of the rpmbuild
# of try TRY.
log_of_try() {
	awk -v t="== build-rpm.sh: rpmbuild, try $1" \
		'$0 == t { f = 1; next } /^== build-rpm\.sh: rpmbuild, try / { f = 0 } f'
}

# configure_results TRY: the results of configure in the log (standard
# input) of try TRY, through configure_filter.
configure_results() {
	log_of_try "$1" | grep -E '^checking .*\.\.\. ' | configure_filter
}

# configure_filter: the results of configure (standard input) that must
# be the same for every architecture and every run: the names of the
# architectures become ARCH; left out are the way to make a ustar tar
# archive (only for make dist; GNU tar fails under emulation, so
# configure finds cpio there) and the checks that measure time (the
# timestamp resolution of the file system, fractional seconds of sleep).
configure_filter() {
	grep -v -e '^checking how to create a ustar tar archive' \
		-e '^checking filesystem timestamp resolution' \
		-e '^checking whether sleep supports fractional seconds' |
		sed 's/aarch64\|x86_64/ARCH/g'
}

# tar_works: whether GNU tar can unpack a file in a directory here.
tar_works() {
	local t=/work/tartest st
	mkdir -p "$t/a/d" "$t/b" && echo x >"$t/a/d/f" || return 1
	tar -cf "$t/t.tar" -C "$t/a" d && tar -xf "$t/t.tar" -C "$t/b" 2>/dev/null &&
		[ -f "$t/b/d/f" ]
	st=$?
	rm -rf "${t:?}"
	return $st
}

container_main() {
	local status

	if [ "${ANGBAND_RPM_CONTAINER-}" != 1 ]; then
		die "--in-container works only in the container of build-rpm.sh"
	fi
	[ $# = 3 ] || die "--in-container needs the architecture, native or" \
		"emulated, and the Packager"
	PACKAGER=$3
	# stdout carries the tar of /work/out; the messages go to stderr.
	exec 3>&1 1>&2
	(container_build "$1" "$2")
	status=$?
	tar -C /work/out -cf - . >&3 || status=1
	return "$status"
}

# ---------------------------------------------------------------------------
# On the host
# ---------------------------------------------------------------------------

# base_image IMAGE ARCH: the image IMAGE of the Docker platform ARCH
# (arm64, amd64) by its digest, NAME@sha256:...; downloads it if it is
# not there.  See base_image in packaging/ubuntu/build-deb.sh: docker run
# and the legacy builder of docker build take the platform of the
# machine from a multi-platform image whatever --platform says, and
# docker pull fails where ~/.docker/config.json names a credential
# helper that is not installed.
base_image() {
	local image=$1 arch=$2 id
	printf 'FROM %s\n' "$image" |
		docker build --platform "linux/$arch" -q - >/dev/null 2>&1
	id=$(docker image inspect --platform "linux/$arch" --format '{{.Id}}' \
		"$image" 2>/dev/null)
	case $id in
	sha256:*) echo "${image%%:*}@$id" ;;
	*) return 1 ;;
	esac
}

# docker_arch ARCH: the Docker platform of the RPM architecture ARCH.
docker_arch() {
	case $1 in
	aarch64) echo arm64 ;;
	x86_64) echo amd64 ;;
	esac
}

# build_one ARCH: the image and the packages of ARCH.
build_one() {
	local arch=$1 darch res st blog base image f how
	local -a pst ref

	darch=$(docker_arch "$arch")
	image=$IMAGE:f$opt_fedora-$arch
	base=$(base_image "fedora:$opt_fedora" "$darch") ||
		die "[$arch] cannot get the image fedora:$opt_fedora for linux/$darch"
	say "[$arch] the image $image from $base (docker build; the first" \
		"time it downloads Fedora packages, a few minutes, more for a" \
		"foreign architecture)"
	if ! blog=$(docker build --platform "linux/$darch" --build-arg "BASE=$base" \
		-t "$image" "$here" 2>&1); then
		printf '%s\n' "$blog" >&2
		die "[$arch] docker build failed"
	fi
	st=$(docker image inspect --format '{{.Architecture}}' "$image")
	[ "$st" = "$darch" ] ||
		die "[$arch] the image $image is for $st, not $darch"
	res=$WORK/$arch
	mkdir "$res" || exit 1
	say "[$arch] rpmbuild in a container (for a foreign architecture" \
		"through emulation, several minutes)"
	# The input: the tarball, this script, the spec file of --spec and the
	# results of configure of the native build if it came first (see
	# container_build), in one tar archive without directories: under
	# emulation GNU tar cannot unpack a file below a directory (see
	# tar_works).  COPYFILE_DISABLE and
	# --no-xattrs keep the tar of macOS from adding ._ files and extended
	# attributes.
	ref=()
	how=native
	if [ "$darch" != "$docker_arch" ]; then
		how=emulated
		[ -f "$WORK/configure-ref.txt" ] && ref=(-C "$WORK" configure-ref.txt)
	fi
	COPYFILE_DISABLE=1 tar --no-xattrs -cf - \
		-C "$(dirname "$tarball")" "${tarball##*/}" -C "$here" build-rpm.sh \
		"${spec_in[@]}" "${ref[@]}" |
		docker run --rm -i --init --platform "linux/$darch" \
			--network none "$image" bash -c \
			'mkdir -p /work/in && cd /work/in && tar -xf - &&
			exec bash /work/in/build-rpm.sh --in-container "$1" "$2" "$3"' \
			bash "$arch" "$how" "$PACKAGER" |
		tar -xf - -C "$res"
	pst=("${PIPESTATUS[@]}")
	st=${pst[1]}
	if [ -n "$opt_keep" ]; then
		[ -f "$res/build.log" ] && cp "$res/build.log" "$keep/build-$arch.log"
		[ -f "$res/rpmlint.txt" ] && cp "$res/rpmlint.txt" "$keep/rpmlint-$arch.txt"
		[ -f "$res/configure.txt" ] &&
			cp "$res/configure.txt" "$keep/configure-$arch.txt"
		[ -d "$res/debug" ] && cp -R "$res/debug" "$keep/debug-$arch"
	fi
	[ "${pst[0]}" = 0 ] || die "[$arch] tar failed"
	[ "$st" = 0 ] || die "[$arch] the build failed (status $st)"
	[ "${pst[2]}" = 0 ] || die "[$arch] could not unpack the results"
	if [ "$darch" = "$docker_arch" ] && [ -s "$res/configure.txt" ]; then
		cp "$res/configure.txt" "$WORK/configure-ref.txt" || exit 1
	fi
	for f in "$res"/*.rpm; do
		[ -f "$f" ] || die "[$arch] no package came back"
		case ${f##*/} in
		"$NAME"-*."$arch".rpm) ;;
		"$NAME"-*.src.rpm) [ -z "$srpm_done" ] || continue ;;
		*) die "[$arch] a package with a wrong name: ${f##*/}" ;;
		esac
		mv -f "$f" "$outdir/" || exit 1
		say "[$arch] wrote $outdir/${f##*/}"
		say "[$arch]   $(wc -c <"$outdir/${f##*/}" | tr -d ' ') bytes," \
			"SHA-256 $(sha256 "$outdir/${f##*/}")"
		case $f in *.src.rpm) srpm_done=1 ;; esac
	done
}

sha256() {
	{ shasum -a 256 "$1" 2>/dev/null || sha256sum "$1"; } | awk '{ print $1 }'
}

# check_spec FILE: FILE, the spec of --spec, must be the spec file of the
# tarball but for the lines that packaging/release/render.sh fills in
# (URL, Source0 and the head lines of the changelog entries); then it
# goes into the container as angband-ru.spec.
check_spec() {
	local base filter
	base=${tarball##*/}
	base=${base%.tar.gz}
	filter='/^(URL|Source0):/ { print $1; next }
		/^%changelog/ { c = 1 }
		c && /^\* / { print "* (changelog entry)"; next }
		{ print }'
	tar -xzOf "$tarball" "$base/packaging/fedora/$NAME.spec" >"$WORK/spec.orig" ||
		die "${tarball##*/} has no $base/packaging/fedora/$NAME.spec"
	if ! diff <(awk "$filter" "$WORK/spec.orig") <(awk "$filter" "$1") \
		>"$WORK/spec.diff"; then
		sed 's/^/build-rpm:   /' "$WORK/spec.diff" >&2
		die "--spec $1 is not the spec file of ${tarball##*/} (< tarball, > --spec)"
	fi
	mkdir "$WORK/spec" && cp "$1" "$WORK/spec/$NAME.spec" || exit 1
	spec_in=(-C "$WORK/spec" "$NAME.spec")
	say "the spec file $1, SHA-256 $(sha256 "$1")"
	sed -n -E 's/^(URL|Source0):[[:space:]]*/build-rpm:   \1: /p' "$1"
}

host_main() {
	local arch line
	opt_arches=
	opt_rev=
	opt_tarball=
	opt_fedora=$FEDORA
	opt_outdir=
	opt_keep=
	opt_ref=
	opt_spec=
	opt_maintainer=$PACKAGER
	spec_in=()
	srpm_done=
	while [ $# -gt 0 ]; do
		case $1 in
		-h | --help)
			usage
			exit 0
			;;
		--arch | --rev | --tarball | --fedora | --outdir | --keep | --configure-ref | \
			--spec | --maintainer)
			[ $# -ge 2 ] || die "$1 needs an argument"
			case $1 in
			--spec) opt_spec=$2 ;;
			--maintainer) opt_maintainer=$2 ;;
			--configure-ref) opt_ref=$2 ;;
			--arch) opt_arches=$2 ;;
			--rev) opt_rev=$2 ;;
			--tarball) opt_tarball=$2 ;;
			--fedora) opt_fedora=$2 ;;
			--outdir) opt_outdir=$2 ;;
			--keep) opt_keep=$2 ;;
			esac
			shift
			;;
		--arch=*) opt_arches=${1#--arch=} ;;
		--rev=*) opt_rev=${1#--rev=} ;;
		--tarball=*) opt_tarball=${1#--tarball=} ;;
		--fedora=*) opt_fedora=${1#--fedora=} ;;
		--outdir=*) opt_outdir=${1#--outdir=} ;;
		--keep=*) opt_keep=${1#--keep=} ;;
		--configure-ref=*) opt_ref=${1#--configure-ref=} ;;
		--spec=*) opt_spec=${1#--spec=} ;;
		--maintainer=*) opt_maintainer=${1#--maintainer=} ;;
		*)
			usage >&2
			die "unknown argument $1"
			;;
		esac
		shift
	done
	case ${opt_arches:-all} in
	all) opt_arches=$ARCHES ;;
	aarch64 | x86_64) ;;
	*) die "--arch must be aarch64 or x86_64: $opt_arches" ;;
	esac
	case $opt_fedora in
	[1-9][0-9]) ;;
	*) die "--fedora must be a release number such as 44: $opt_fedora" ;;
	esac
	[ -z "$opt_rev" ] || [ -z "$opt_tarball" ] ||
		die "--rev and --tarball do not go together"
	# The Packager: "NAME <ADDRESS>", without the characters that the
	# other recipes of the release cannot take (see
	# packaging/release/render.sh).
	case $opt_maintainer in
	*[\"\'\$\`\\%]* | *[[:cntrl:]]*)
		die "--maintainer: no quotes, %, \$, \`, \\ or control characters: $opt_maintainer" ;;
	?*" <"?*@?*">") ;;
	*) die "--maintainer must be \"NAME <ADDRESS>\": $opt_maintainer" ;;
	esac
	PACKAGER=$opt_maintainer
	if [ -n "$opt_spec" ]; then
		[ -f "$opt_spec" ] || die "no file $opt_spec"
		opt_spec=$(cd "$(dirname "$opt_spec")" && pwd)/${opt_spec##*/}
	fi

	here=$(cd "$(dirname "$0")" && pwd) || exit 1
	top=$(cd "$here/../.." && pwd) || exit 1
	command -v docker >/dev/null 2>&1 || die "docker not found"
	docker_arch=$(docker info --format '{{.Architecture}}' 2>/dev/null) ||
		die "docker does not run (colima start?)"
	case $docker_arch in
	aarch64 | arm64) docker_arch=arm64 ;;
	x86_64 | amd64) docker_arch=amd64 ;;
	esac
	# The native architecture first: its results of configure are the
	# reference for the emulated build.
	case "$docker_arch $opt_arches" in
	"amd64 aarch64 x86_64") opt_arches="x86_64 aarch64" ;;
	esac
	if [ -n "$opt_keep" ] && { [ -e "$opt_keep" ] || [ -L "$opt_keep" ]; }; then
		die "--keep $opt_keep already exists"
	fi

	outdir=${opt_outdir:-$top/dist}
	mkdir -p "$outdir" || exit 1
	outdir=$(cd "$outdir" && pwd) || exit 1
	if [ -n "$opt_keep" ]; then
		mkdir -p -- "$opt_keep" || exit 1
		keep=$(cd "$opt_keep" && pwd) || exit 1
	fi
	WORK=$(mktemp -d "${TMPDIR:-/tmp}/build-rpm.XXXXXX") ||
		die "cannot make a temporary directory"
	trap 'rm -rf "${WORK:?}"' EXIT
	trap 'echo; die "interrupted"' INT TERM
	if [ -n "$opt_ref" ]; then
		grep -q '^checking ' "$opt_ref" 2>/dev/null ||
			die "--configure-ref $opt_ref: no results of configure there"
		cp "$opt_ref" "$WORK/configure-ref.txt" || exit 1
	fi

	start=$SECONDS
	if [ -n "$opt_tarball" ]; then
		[ -f "$opt_tarball" ] || die "no file $opt_tarball"
		case ${opt_tarball##*/} in
		"$NAME"-*.tar.gz) ;;
		*) die "not a release tarball $NAME-<version>.tar.gz: $opt_tarball" ;;
		esac
		tarball=$(cd "$(dirname "$opt_tarball")" && pwd)/${opt_tarball##*/}
		say "the tarball $tarball, SHA-256 $(sha256 "$tarball")"
	else
		line=$("$top/packaging/release/make-tarball.sh" --rev "${opt_rev:-HEAD}" \
			--outdir "$outdir") || die "make-tarball.sh failed"
		printf '%s\n' "$line" | sed 's/^make-tarball: /build-rpm: /'
		line=$(printf '%s\n' "$line" | tail -n 1)
		tarball=${line#*  }
		[ -f "$tarball" ] || die "make-tarball.sh wrote no tarball"
	fi
	[ -z "$opt_spec" ] || check_spec "$opt_spec"
	for arch in $opt_arches; do
		build_one "$arch"
	done
	say "done in $((SECONDS - start)) s"
}

if [ "${1-}" = --in-container ]; then
	shift
	container_main "$@"
else
	host_main "$@"
fi
