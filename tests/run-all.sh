#!/usr/bin/env bash
#
# Run all the checks of the conversion of the game to UTF-8 and print a
# summary.
#
# Usage: tests/run-all.sh [options]
#
# The checks, in this order (see "tests/run-all.sh" in tests/README.md):
#
#   source-chars    every character of src/*.c and src/*.h is UTF-8 and
#                   in KOI8-R (the Python check of ENCODING.md)
#   roundtrip       the text files of lib/ and readme.txt, history.txt:
#                   UTF-8 -> KOI8-R -> UTF-8 gives the same bytes; the
#                   English documents are UTF-8
#   recode-history  the commits that converted files from KOI8-R or
#                   Latin-1 to UTF-8 changed nothing else: old -> UTF-8
#                   is the new file, and back (needs the git history)
#   unit            tests/unit/run.sh
#   birth           tests/birth-keys.txt in a UTF-8 (--strict) and a
#                   KOI8-R terminal: splash screen, a new character, save
#   raw             tests/compare-raw.sh on the data caches of "birth"
#   savefile        the reference savefile loads, in both terminals
#   graphics        -g, a name with ё and Ё typed in, in both terminals
#   output-files    character dump, HTML screenshot, dumps of settings
#                   and spoilers: UTF-8, the same in both terminals
#   filenames       -uАрагорн, "дамп.txt", "снимок.html", Арагорн.prf:
#                   UTF-8 file names, in both terminals
#   layout          the keymaps of the Russian keyboard layout
#                   (lib/pref/keys-ru.prf): ш is i, н is yes ..., in
#                   both keysets and both terminals
#   stderr          the error message without lib/ comes in the
#                   character set of the locale (UTF-8, KOI8-R, C)
#   install         configure --enable-user-dirs, make install DESTDIR=,
#                   then the installed game, its files read-only, with
#                   -du=: a new character, load, death, high score, in
#                   both terminals; the data caches made again after an
#                   update of lib/edit
#   asm             tests/compare-asm.sh of commit 4d067c3 against
#                   3ed5ef4, the check of task T1.2 (only with --asm)
#   linux           this script in the Linux container
#                   (tests/linux/run.sh), with --no-linux
#
# The game must be built in the tree (CC=gcc-16 ./configure && make on
# macOS, ./configure && make on Linux), or use --build.  The game runs
# only through tests/ptyrun.py, on copies of lib/ in a temporary
# directory and with -du= there, so neither the tree nor
# ~/.angband/Angband changes.
#
# Exit status: 0 if every check is ok or skipped; 1 if some check
# failed; 2 on a usage error, if the game is not built, or if the run was
# interrupted.
#
# The script needs bash (3.2 on macOS is enough) and python3 3.9 or
# newer, and runs on macOS and Linux (in the container too).

# The terminals of the checks in the pseudo-terminal: locale, encoding of
# the output (see "The locale" in tests/README.md).
UTF8_TERM="--locale ru_RU.UTF-8 --encoding utf-8"
KOI8_TERM="--locale ru_RU.KOI8-R --encoding koi8-r"

# The text that the checks expect.  The walls of the town are U+2592 in
# a UTF-8 terminal and the KOI8-R byte 0x91 (the same character) in the
# KOI8-R locale of glibc; the KOI8-R locale of macOS has no box drawing
# characters, and the game draws the walls as "#" there.
WALLS_UTF8='▒▒▒▒▒'
if [ "$(uname -s)" = Darwin ]; then
	WALLS_KOI8='#####'
else
	WALLS_KOI8='▒▒▒▒▒'
fi

# The commits of the check "asm" (task T1.2): the UTF-8 sources and the
# last commit with the KOI8-R sources.
ASM_NEW=4d067c3
ASM_OLD=3ed5ef4

ALL_CHECKS="source-chars roundtrip recode-history unit birth raw savefile
graphics output-files filenames layout stderr install asm linux"
# Checks that --quick leaves out (the long scenarios).
QUICK_SKIP="graphics output-files filenames layout install"

usage() {
	cat <<'EOF'
usage: tests/run-all.sh [options]

Runs all the checks of the game and prints a summary: the characters of
the sources, the conversion of the text files, the unit tests, the game
in a pseudo-terminal (UTF-8 and KOI8-R), the data caches, the files that
the game writes, and the same in the Linux container.

  --build        build the game first: ./configure (with CC=gcc-16 on
                 macOS, unless CC is set) if the tree is not configured,
                 then make
  --quick        leave out the long scenarios (graphics, output-files,
                 filenames, layout, install), here and in the container
  --no-linux     do not run the checks in the Linux container
  --asm          also compare the assembly code of commit 4d067c3 with
                 that of 3ed5ef4 (task T1.2; about a minute)
  --only LIST    run only the checks in LIST (names separated by commas)
  --keep DIR     keep the logs, screens and lib copies in DIR, which must
                 not exist (by default a temporary directory, removed)
  -h, --help     show this help

Checks: source-chars roundtrip recode-history unit birth raw savefile
graphics output-files filenames layout stderr install asm linux

Exit status: 0 if every check is ok or skipped, 1 if some check failed,
2 on a usage error, if the game is not built, or if interrupted.
See "tests/run-all.sh" in tests/README.md.
EOF
}

say() {
	echo "run-all: $*"
}

die() {
	echo "run-all: $*" >&2
	exit 2
}

# ---------------------------------------------------------------------------
# Options
# ---------------------------------------------------------------------------

opt_build=
opt_quick=
opt_linux=1
opt_asm=
opt_only=
opt_keep=
while [ $# -gt 0 ]; do
	case $1 in
	-h | --help)
		usage
		exit 0
		;;
	--build) opt_build=1 ;;
	--quick) opt_quick=1 ;;
	--no-linux) opt_linux= ;;
	--asm) opt_asm=1 ;;
	--only | --keep)
		if [ $# -lt 2 ] || [ -z "$2" ]; then
			echo "run-all: $1 needs a value" >&2
			usage >&2
			exit 2
		fi
		if [ "$1" = --only ]; then opt_only=$2; else opt_keep=$2; fi
		shift
		;;
	--only=*) opt_only=${1#--only=} ;;
	--keep=*) opt_keep=${1#--keep=} ;;
	*)
		echo "run-all: unknown argument $1" >&2
		usage >&2
		exit 2
		;;
	esac
	shift
done

if [ -n "$opt_only" ]; then
	for c in ${opt_only//,/ }; do
		case " $(echo $ALL_CHECKS) " in
		*" $c "*) ;;
		*) die "unknown check in --only: $c (checks: $(echo $ALL_CHECKS))" ;;
		esac
	done
fi
if [ -n "$opt_keep" ] && { [ -e "$opt_keep" ] || [ -L "$opt_keep" ]; }; then
	die "--keep $opt_keep already exists"
fi

top=$(cd "$(dirname "$0")/.." && pwd) || exit 2
cd "$top" || exit 2

command -v python3 >/dev/null 2>&1 || die "python3 not found"
python3 -c 'import sys; sys.exit(sys.version_info < (3, 9))' ||
	die "python3 is older than 3.9"
if [ -z "$opt_build" ] && [ ! -x src/angband ]; then
	die "the game is not built: run CC=gcc-16 ./configure && make" \
		"(macOS) or ./configure && make (Linux), or use --build"
fi

# ---------------------------------------------------------------------------
# The work directory
# ---------------------------------------------------------------------------

if [ -n "$opt_keep" ]; then
	mkdir -p -- "$opt_keep" || exit 2
	WORK=$(cd "$opt_keep" && pwd) || exit 2
else
	WORK=$(mktemp -d "${TMPDIR:-/tmp}/run-all.XXXXXX") ||
		die "cannot make a temporary directory"
fi
cleanup() {
	if [ -z "$opt_keep" ]; then
		# The check "install" makes its install directory read-only.
		chmod -R u+w "${WORK:?}" 2>/dev/null
		rm -rf "${WORK:?}"
	fi
}
trap cleanup EXIT
trap 'echo; say "interrupted"; exit 2' INT TERM

# The tools put their temporary files here too (ptyrun.py, unit tests,
# compare-asm.sh), so nothing is left behind if a run is interrupted.
mkdir -p "$WORK/tmp" || exit 2
export TMPDIR=$WORK/tmp
# ptyrun.py prints the command of the game, which may have KOI8-R bytes;
# Python must not write byte code into tests/.
export PYTHONIOENCODING=utf-8:surrogateescape PYTHONDONTWRITEBYTECODE=1

# The helper for the checks of files, in Python: "check.py COMMAND ...".
cat >"$WORK/check.py" <<'PYEOF'
import os, re, subprocess, sys

CYR = re.compile('[Ѐ-ӿ]')
problems = []


def bad(msg):
    problems.append(msg)
    print('  BAD:', msg)


def read(path):
    with open(path, 'rb') as f:
        return f.read()


def utf8(path, data=None):
    """The text of a file that must be strict UTF-8, or None."""
    if data is None:
        data = read(path)
    try:
        return data.decode('utf-8')
    except UnicodeDecodeError as e:
        bad('%s: not UTF-8: %s' % (path, e))
        return None


def to_koi8(path, text):
    """KOI8-R bytes of text, or None if a character is not in KOI8-R."""
    try:
        return text.encode('koi8_r')
    except UnicodeEncodeError:
        chars = sorted(set(c for c in text if c.encode('koi8_r', 'replace') == b'?' and c != '?'))
        bad('%s: characters that KOI8-R does not have: %s'
            % (path, ' '.join('U+%04X %s' % (ord(c), c) for c in chars)))
        return None


def cmd_chars(files):
    """Every file is UTF-8 and every character is in KOI8-R."""
    for f in files:
        text = utf8(f)
        if text is not None:
            to_koi8(f, text)
    print('chars: %d files checked' % len(files))


SKIP_DIRS = {'apex', 'bone', 'data', 'save', 'user'}
BINARY = ('.fon', '.raw', '.bmp', '.wav', '.au', '.ico')
RUSSIAN_DOCS = ['readme.txt', 'history.txt']


def lib_text_files(top):
    out = []
    lib = os.path.join(top, 'lib')
    for d, dirs, files in os.walk(lib):
        if d == lib:
            dirs[:] = [x for x in dirs if x not in SKIP_DIRS]
        dirs.sort()
        for n in sorted(files):
            if not n.endswith(BINARY):
                out.append(os.path.relpath(os.path.join(d, n), top))
    return out


def cmd_roundtrip(top):
    """UTF-8 -> KOI8-R -> UTF-8 of the text of the game; the other
    documents are UTF-8."""
    os.chdir(top)
    russian = lib_text_files(top) + RUSSIAN_DOCS
    nonascii = 0
    for f in russian:
        data = read(f)
        text = utf8(f, data)
        if text is None:
            continue
        koi8 = to_koi8(f, text)
        if koi8 is None:
            continue
        if koi8.decode('koi8_r').encode('utf-8') != data:
            bad('%s: UTF-8 -> KOI8-R -> UTF-8 changes the bytes' % f)
        if any(b >= 0x80 for b in data):
            nonascii += 1
    english = sorted(n for n in os.listdir('.')
                     if n.endswith(('.eng', '.md'))) + ['tests/README.md']
    for f in english:
        utf8(f)
    print('roundtrip: %d text files of lib/ and the Russian documents '
          '(%d of them not ASCII) through KOI8-R and back; %d English '
          'documents UTF-8' % (len(russian), nonascii, len(english)))
    if len(russian) < 50:
        bad('only %d text files found in lib/' % len(russian))


# The commits that converted files to UTF-8: commit, paths, the old
# character set, and how many files they converted.
HISTORY = [
    ('4d067c3', ['src/'], 'koi8_r', 35, 'T1.2, the C sources'),
    ('0d1ff21', ['history.txt', 'readme.txt'], 'koi8_r', 2,
     'T1.3, the Russian documents'),
    ('0d1ff21', ['THANKS.eng', 'changes.eng'], 'latin-1', 2,
     'T1.3, the Latin-1 documents'),
    ('07e9227', ['lib/'], 'koi8_r', 24, 'T3.1, the text files of lib/'),
    ('36f8baf', ['lib/'], 'koi8_r', 3, 'T3.2, the Lua scripts'),
]


def git(top, *args):
    return subprocess.run(('git', '-C', top) + args, check=True,
                          stdout=subprocess.PIPE,
                          stderr=subprocess.DEVNULL).stdout


def cmd_recode_history(top):
    """KOI8-R (or Latin-1) -> UTF-8 -> back for every converted file."""
    try:
        git(top, 'rev-parse', '--git-dir')
    except (OSError, subprocess.CalledProcessError):
        print('no git repository in %s' % top)
        sys.exit(77)
    for commit, _, _, _, _ in HISTORY:
        try:
            git(top, 'rev-parse', '--verify', '--quiet', commit + '^^{commit}')
        except subprocess.CalledProcessError:
            print('the git history has no commit %s (or its parent)' % commit)
            sys.exit(77)
    for commit, paths, enc, count, what in HISTORY:
        names = git(top, 'diff', '--name-only', '-z', '--diff-filter=M',
                    commit + '^', commit, '--', *paths).split(b'\0')[:-1]
        for n in names:
            name = n.decode()
            old = git(top, 'cat-file', 'blob', '%s^:%s' % (commit, name))
            new = git(top, 'cat-file', 'blob', '%s:%s' % (commit, name))
            try:
                ok = (old.decode(enc).encode('utf-8') == new
                      and new.decode('utf-8').encode(enc) == old)
            except UnicodeError:
                ok = False
            if not ok:
                bad('%s %s: not the same text in %s and UTF-8'
                    % (commit, name, enc))
        print('recode-history: %s (%s): %d files, %s -> UTF-8 -> %s'
              % (commit, what, len(names), enc, enc))
        if len(names) != count:
            bad('%s: %d files converted, expected %d'
                % (commit, len(names), count))


def cmd_utf8(args):
    """Text files written by the game: UTF-8, with Russian text."""
    need = []
    while args and args[0].startswith('--contains='):
        need.append(args.pop(0)[len('--contains='):])
    for f in args:
        if not os.path.exists(f):
            bad('%s: missing' % f)
            continue
        text = utf8(f)
        if text is None:
            continue
        ncyr = len(CYR.findall(text))
        print('  %s: %d bytes, UTF-8, %d Cyrillic letters'
              % (f, len(text.encode()), ncyr))
        if ncyr == 0:
            bad('%s: no Cyrillic letters' % f)
        if '�' in text:
            bad('%s: U+FFFD in the text' % f)
        for s in need:
            if s not in text:
                bad('%s: no %r' % (f, s))


SEP = b'#=#=#=#=#=#=#=#=#=#=#=#=#=#=#=#=#=#=#=#'
PRF_BLOCKS = ['Options Dump', 'Keymap Dump', 'Macro Dump',
              'Monster attr/chars', 'Object attr/chars',
              'Feature attr/chars', 'Flavor attr/chars', 'Colors']


def cmd_prf(initial, result):
    """The pref file after the dumps: UTF-8, every block once, the lines
    of the player outside the blocks as they were."""
    data = read(result)
    if utf8(result, data) is None:
        return
    lines = data.split(b'\n')
    outside, blocks, cur = [], {}, None
    for l in lines:
        if l.startswith(SEP):
            m = re.match(re.escape(SEP) + rb' (begin|end) (.*)$', l)
            if not m:
                bad('%s: a bad mark %r' % (result, l))
                continue
            mark = m.group(2).decode()
            if m.group(1) == b'begin':
                if cur is not None:
                    bad('%s: begin %s inside %s' % (result, mark, cur))
                cur = mark
                blocks.setdefault(mark, []).append([])
            else:
                if cur != mark:
                    bad('%s: end %s, but the open block is %s'
                        % (result, mark, cur))
                cur = None
            continue
        if cur is None:
            outside.append(l)
        else:
            blocks[cur][-1].append(l)
    if cur is not None:
        bad('%s: block %s not closed' % (result, cur))
    for mark in PRF_BLOCKS:
        n = len(blocks.get(mark, []))
        if n != 1:
            bad('%s: block %r %d times' % (result, mark, n))
    comments = 0
    for mark, bl in blocks.items():
        for b in bl:
            for l in b:
                if l.startswith(b'#'):
                    comments += bool(CYR.search(l.decode('utf-8', 'replace')))
                elif any(c >= 0x80 for c in l):
                    bad('%s: a data line that is not ASCII in %s: %r'
                        % (result, mark, l))
    if comments == 0:
        bad('%s: no comments with Cyrillic letters in the blocks' % result)
    if outside != read(initial).split(b'\n'):
        bad('%s: the lines outside the blocks are not those of %s'
            % (result, initial))
    print('  %s: UTF-8, %d blocks once each, %d comments with Cyrillic '
          'letters, the lines of the player kept'
          % (result, len(PRF_BLOCKS), comments))


def cmd_names(args):
    """The names of the files in directories are UTF-8; the given names
    (relative to the first directory) exist."""
    d = args[0]
    for sub in ('save', 'user'):
        p = os.path.join(os.fsencode(d), sub.encode())
        for n in sorted(os.listdir(p)):
            try:
                n.decode('utf-8')
            except UnicodeDecodeError:
                bad('%s/%s: a file name that is not UTF-8: %r' % (d, sub, n))
    for name in args[1:]:
        if os.path.exists(os.path.join(d, name)):
            print('  %s: there' % name)
        else:
            bad('%s: missing in %s' % (name, d))


# The Russian keyboard layout: the letters and the Latin characters of the
# same keys, without and with Shift.
LAYOUT = list(zip('йцукенгшщзхъфывапролджэячсмитьбюё'
                  'ЙЦУКЕНГШЩЗХЪФЫВАПРОЛДЖЭЯЧСМИТЬБЮЁ',
                  "qwertyuiop[]asdfghjkl;'zxcvbnm,.`"
                  'QWERTYUIOP{}ASDFGHJKL:"ZXCVBNM<>~'))


def prf_keymaps(path):
    """The keymaps of a pref file: (mode, key) -> action, as written."""
    maps, act = {}, None
    with open(path, encoding='utf-8') as f:
        for line in f:
            line = line.rstrip('\n')
            if line.startswith('A:'):
                act = line[2:]
            elif line.startswith('C:'):
                mode, key = line[2:].split(':', 1)
                if (int(mode), key) in maps:
                    bad('%s: %s twice' % (path, line))
                maps[(int(mode), key)] = act
    return maps


def cmd_keymaps(top):
    """lib/pref/keys-ru.prf maps every Russian letter, in both keysets,
    to what the Latin key does there (its keymap in pref.prf, or the key
    itself; ` is Escape), and pref-gcu.prf includes it."""
    pref = os.path.join(top, 'lib', 'pref')
    base = prf_keymaps(os.path.join(pref, 'pref.prf'))
    ru = prf_keymaps(os.path.join(pref, 'keys-ru.prf'))
    want = {}
    for mode in (0, 1):
        for r, l in LAYOUT:
            want[(mode, r)] = base.get((mode, l), '\\e' if l == '`' else l)
    for k in sorted(set(want) | set(ru)):
        if ru.get(k) != want.get(k):
            bad('keys-ru.prf: C:%d:%s is %r, expected %r'
                % (k[0], k[1], ru.get(k), want.get(k)))
    with open(os.path.join(pref, 'pref-gcu.prf'), encoding='utf-8') as f:
        if '%:keys-ru.prf' not in f.read().split('\n'):
            bad('pref-gcu.prf does not include keys-ru.prf')
    latin = dict(LAYOUT)
    print('keymaps: keys-ru.prf has %d keymaps: %d letters in 2 keysets, '
          '%d actions from the keymaps of pref.prf'
          % (len(ru), len(LAYOUT),
             sum(1 for m, r in want if (m, latin[r]) in base)))


def cmd_screens(keys, screens):
    """The lines "#= TEXT" and "#! TEXT" of a keys file: the screen after
    the step before them has (or has not) TEXT on a line.  The screens are
    those of ptyrun.py --screen-out, taken before every step: the screen
    after step N is the one before step N + 1, or the final one."""
    expect, step = [], 0
    with open(keys, encoding='utf-8') as f:
        for n, line in enumerate(f, 1):
            s = line.strip()
            m = re.match(r'#([=!]) (.*)$', s)
            if m:
                expect.append((step, n, m.group(1), m.group(2)))
            elif s and not s.startswith('#'):
                step += 1
    shots, cur, last = {}, None, None
    with open(screens, encoding='utf-8') as f:
        text = f.read()
    for part in re.split(r'^(=== .* ===)\n', text, flags=re.M)[1:]:
        m = re.match(r'=== (?:before step (\d+),|final screen)', part)
        if m:
            cur = int(m.group(1)) - 1 if m.group(1) else step
            continue
        if part != '(screen unchanged)\n':
            last = part.split('\n')
        shots[cur] = last
    for st, n, kind, want in expect:
        lines = shots.get(st)
        if lines is None:
            bad('%s:%d: no screen after step %d' % (keys, n, st))
        elif (kind == '=') != any(want in l for l in lines):
            bad('%s:%d: the screen after step %d %s %r'
                % (keys, n, st, 'has no' if kind == '=' else 'has', want))
    print('  screens: %d steps, %d expectations checked'
          % (step, len(expect)))


# The files of lib/ that "make install" installs with --enable-user-dirs:
# those that the game reads, not delete.me.
INSTALLED_LIB_DIRS = ('edit', 'file', 'help', 'info', 'pref', 'script')
LIB_PATH = 'share/angband-ru/lib'


def walk_files(top):
    """The files and directories under top, relative, sorted."""
    out = []
    for d, dirs, files in os.walk(top):
        dirs.sort()
        for n in dirs + sorted(files):
            out.append(os.path.relpath(os.path.join(d, n), top))
    return out


def cmd_installed(prefix, tree, listfile):
    """What "make install" put into prefix: bin/angband-ru and the files
    of lib/ that the game reads, the same bytes as in the tree, readable
    by all; nothing else, no setuid or setgid bit."""
    import stat
    with open(listfile, 'rb') as f:
        names = [n.decode() for n in f.read().split(b'\0') if n]
    want = {'bin/angband-ru'}
    for n in names:
        parts = n.split('/')
        if (len(parts) == 3 and parts[0] == 'lib'
                and parts[1] in INSTALLED_LIB_DIRS
                and parts[2] not in ('delete.me', 'Makefile.am',
                                     'Makefile.in')):
            want.add(LIB_PATH + n[len('lib'):])
    have = set()
    for rel in walk_files(prefix):
        path = os.path.join(prefix, rel)
        st = os.lstat(path)
        if st.st_mode & (stat.S_ISUID | stat.S_ISGID):
            bad('%s: setuid or setgid (mode %o)' % (rel, st.st_mode))
        if stat.S_ISDIR(st.st_mode):
            continue
        have.add(rel)
        if not stat.S_ISREG(st.st_mode):
            bad('%s: not a regular file' % rel)
        elif st.st_mode & 0o444 != 0o444:
            bad('%s: not readable by all (mode %o)' % (rel, st.st_mode))
    for rel in sorted(have - want):
        bad('%s: installed, but not expected' % rel)
    for rel in sorted(want - have):
        bad('%s: not installed' % rel)
    for rel in sorted(have & want):
        path = os.path.join(prefix, rel)
        if rel == 'bin/angband-ru':
            if not os.access(path, os.X_OK):
                bad('%s: not executable' % rel)
            libdir = os.path.join(prefix, LIB_PATH) + '/'
            if libdir.encode() not in read(path):
                bad('%s: the path %s is not in the program' % (rel, libdir))
        elif read(path) != read(os.path.join(tree, 'lib',
                                             rel[len(LIB_PATH) + 1:])):
            bad('%s: not the same bytes as in the tree' % rel)
    print('installed: %d files in %s (bin/angband-ru and %d files of lib/)'
          % (len(have), prefix, len(have) - 1))


def cmd_snapshot(top):
    """Every file and directory under top: mode, size, modification and
    status change time."""
    for rel in walk_files(top):
        st = os.lstat(os.path.join(top, rel))
        print('%o %d %d %d %s' % (st.st_mode, st.st_size, st.st_mtime_ns,
                                  st.st_ctime_ns, rel))


def cmd_userdir(lib, uid, *opts):
    """The lib copy of a run of the installed game, with -du=<lib>/user:
    the game wrote only into user/, and there into save/, apex/, bone/ and
    data/ (the savefile, the high scores, the data caches)."""
    top = sorted(os.listdir(lib))
    if top != ['user']:
        bad('%s: %s, not only user/' % (lib, ' '.join(top)))
    user = os.path.join(lib, 'user')
    for sub in ('save', 'apex', 'bone', 'data'):
        if not os.path.isdir(os.path.join(user, sub)):
            bad('%s/%s: no directory' % (user, sub))
    save = os.path.join(user, 'save', uid + '.Test')
    if not os.path.isfile(save):
        bad('%s: missing' % save)
    raw = sorted(n for n in os.listdir(os.path.join(user, 'data'))
                 if n.endswith('.raw'))
    if len(raw) != 13:
        bad('%s/data: %d .raw files, not 13' % (user, len(raw)))
    scores = os.path.join(user, 'apex', 'scores.raw')
    size = os.path.getsize(scores) if os.path.isfile(scores) else -1
    if size < 0:
        bad('%s: missing' % scores)
    elif '--scores' in opts and size == 0:
        bad('%s: empty, no high score' % scores)
    print('  %s: user/ only; save/%s.Test, %d data caches, scores.raw of '
          '%d bytes' % (lib, uid, len(raw), size))


def cmd_mtimes(old, new, *changed):
    """The data caches in two directories: the same names; the files named
    in changed were made again (newer), the others were not."""
    names = sorted(n for n in os.listdir(old) if n.endswith('.raw'))
    if names != sorted(n for n in os.listdir(new) if n.endswith('.raw')):
        bad('%s and %s: not the same .raw files' % (old, new))
        return
    made = [n for n in names if os.stat(os.path.join(old, n)).st_mtime_ns
            != os.stat(os.path.join(new, n)).st_mtime_ns]
    if made != sorted(changed):
        bad('made again: %s, expected: %s'
            % (' '.join(made) or 'none', ' '.join(sorted(changed)) or 'none'))
    print('  %d data caches, made again: %s'
          % (len(names), ' '.join(made) or 'none'))


def main():
    cmd, args = sys.argv[1], sys.argv[2:]
    if cmd == 'chars':
        cmd_chars(args)
    elif cmd == 'roundtrip':
        cmd_roundtrip(args[0])
    elif cmd == 'recode-history':
        cmd_recode_history(args[0])
    elif cmd == 'utf8':
        cmd_utf8(args)
    elif cmd == 'prf':
        cmd_prf(args[0], args[1])
    elif cmd == 'names':
        cmd_names(args)
    elif cmd == 'keymaps':
        cmd_keymaps(args[0])
    elif cmd == 'screens':
        cmd_screens(args[0], args[1])
    elif cmd == 'installed':
        cmd_installed(args[0], args[1], args[2])
    elif cmd == 'snapshot':
        cmd_snapshot(args[0])
    elif cmd == 'userdir':
        cmd_userdir(*args)
    elif cmd == 'mtimes':
        cmd_mtimes(*args)
    else:
        sys.exit('check.py: unknown command ' + cmd)
    if problems:
        print('%d problem(s)' % len(problems))
        sys.exit(1)


main()
PYEOF

pycheck() {
	python3 "$WORK/check.py" "$@"
}

# ---------------------------------------------------------------------------
# Helpers for the checks
# ---------------------------------------------------------------------------

# A check that cannot run: "skip REASON" (the caller returns 77).
skip() {
	echo "$*" >"$WORK/skip-reason"
	echo "skipped: $*"
}

# ptyrun NAME [ptyrun options]: runs tests/ptyrun.py with the report in
# $CDIR/NAME.report and the screens in $CDIR/NAME.screens; prints the
# lines of the report that tell what happened.
ptyrun() {
	local name=$1 st
	shift
	python3 tests/ptyrun.py --timeout 150 \
		--screen-out "$CDIR/$name.screens" "$@" >"$CDIR/$name.report" 2>&1
	st=$?
	LC_ALL=C grep -a -E '^ptyrun: (game|timeout|found|MISSING|note|OK|FAIL|[0-9]+ key)' \
		"$CDIR/$name.report" | sed "s/^ptyrun:/  $name:/"
	[ $st = 0 ] || echo "  $name: FAILED (ptyrun status $st, report: $name.report)"
	return $st
}

# both FUNCTION [ARGS...]: runs "FUNCTION utf8 ARGS" and "FUNCTION koi8
# ARGS" at the same time, one game in a UTF-8 and one in a KOI8-R
# terminal (the games mostly wait for keys), and fails if either fails.
both() {
	local f=$1 p1 p2 s1 s2
	shift
	"$f" utf8 "$@" >"$CDIR/utf8.out" 2>&1 &
	p1=$!
	"$f" koi8 "$@" >"$CDIR/koi8.out" 2>&1 &
	p2=$!
	wait $p1
	s1=$?
	wait $p2
	s2=$?
	cat "$CDIR/utf8.out" "$CDIR/koi8.out"
	[ $s1 = 0 ] && [ $s2 = 0 ]
}

# term T: the ptyrun options of the terminal T (utf8 or koi8), with
# --strict: in a UTF-8 terminal the output must be UTF-8.
term() {
	case $1 in
	utf8) echo "$UTF8_TERM --strict" ;;
	koi8) echo "$KOI8_TERM --strict" ;;
	esac
}

walls() {
	case $1 in
	utf8) echo "$WALLS_UTF8" ;;
	koi8) echo "$WALLS_KOI8" ;;
	esac
}

# The checks in a pseudo-terminal need the game and both locales.
need_game() {
	if [ ! -x src/angband ]; then
		skip "no game: src/angband was not built"
		return 1
	fi
	need_locales
}

need_locales() {
	local loc
	for loc in ru_RU.UTF-8 ru_RU.KOI8-R; do
		if ! python3 -c 'import locale, sys
locale.setlocale(locale.LC_CTYPE, sys.argv[1])' "$loc" 2>/dev/null; then
			skip "the system has no locale $loc"
			return 1
		fi
	done
}

# A copy of lib/ with the reference savefile as lib/save/<uid>.Test.
lib_with_save() {
	cp -R lib "$1" &&
	cp tests/ref-save/501.Test "$1/save/$(id -u).Test"
}

# ---------------------------------------------------------------------------
# The checks.  Each runs in a subshell with its output in a log, in
# $CDIR = $WORK/<check>; status 0 ok, 77 skipped (reason from skip), else
# failed.
# ---------------------------------------------------------------------------

check_source_chars() {
	pycheck chars src/*.c src/*.h
}

check_roundtrip() {
	pycheck roundtrip "$top"
}

check_recode_history() {
	local out st
	out=$(pycheck recode-history "$top")
	st=$?
	echo "$out"
	[ $st = 77 ] && skip "$(echo "$out" | tail -n 1)"
	return $st
}

check_unit() {
	tests/unit/run.sh
}

# A new character with tests/birth-keys.txt; the lib copy is kept for
# the check "raw".
birth_one() {
	# shellcheck disable=SC2046
	ptyrun "$1" $(term "$1") --keys-file tests/birth-keys.txt \
		--expect 'Провалы Ангбэнда' --expect '3.0.5r-utf8' \
		--expect "$(walls "$1")" --expect 'Сохранение... сделано.' \
		--keep-lib "$CDIR/$1-lib" -- -mgcu -n -uTest
}

check_birth() {
	need_game || return 77
	both birth_one
}

check_raw() {
	local t st=0 n=0
	for t in utf8 koi8; do
		if [ -d "$WORK/birth/$t-lib/data" ]; then
			n=$((n + 1))
			echo "$t terminal:"
			tests/compare-raw.sh "$WORK/birth/$t-lib/data" || st=1
		fi
	done
	if [ $n = 0 ]; then
		case $(cat "$WORK/birth.result" 2>/dev/null) in
		'')
			skip "needs the check birth"
			return 77
			;;
		skipped)
			skip "the check birth was skipped"
			return 77
			;;
		esac
		echo "the check birth kept no data caches"
		return 1
	fi
	return $st
}

savefile_one() {
	# shellcheck disable=SC2046
	ptyrun "$1" $(term "$1") --lib "$CDIR/lib" \
		--keys '\p{3}\s' --keys C --keys c --keys '\e' --keys '\e' \
		--keys '^x' --keys '\p{2}\e' \
		--expect 'Введите имя для вашего героя: Test' \
		--expect 'Имя    Test' --expect 'Класс  Маг' \
		--expect "$(walls "$1")" -- -mgcu -uTest
}

check_savefile() {
	need_game || return 77
	lib_with_save "$CDIR/lib" || return 1
	both savefile_one
}

graphics_one() {
	# shellcheck disable=SC2046
	ptyrun "$1" $(term "$1") --keys-file tests/keys/birth-yo.keys \
		--expect 'Пётр Ёжиков' --expect '▒▒▒▒▒' \
		--expect 'Сохранение... сделано.' -- -mgcu -g -n -uTest
}

check_graphics() {
	need_game || return 77
	both graphics_one
}

output_files_one() {
	# shellcheck disable=SC2046
	ptyrun "$1" $(term "$1") --lib "$CDIR/lib" \
		--keys-file tests/keys/output-files.keys \
		--expect 'Фиал Галадриэли' --expect 'Снимок экрана сохранен.' \
		--expect '(Инвентарь)' --expect 'Сохранение... сделано.' \
		--keep-lib "$CDIR/$1-lib" -- -mgcu -uTest
}

OUTPUT_FILES="Test.txt dump.html Test.prf obj-desc.spo artifact.spo
mon-desc.spo mon-info.spo"

check_output_files() {
	local st=0 t f
	need_game || return 77
	lib_with_save "$CDIR/lib" &&
	cp tests/keys/output-files.prf "$CDIR/lib/user/Test.prf" || return 1
	both output_files_one || st=1
	for t in utf8 koi8; do
		[ -d "$CDIR/$t-lib" ] || continue
		echo "$t terminal:"
		(cd "$CDIR/$t-lib/user" &&
			pycheck utf8 \
				'--contains=[Angband 3.0.5r-utf8 Информация о герое]' \
				'--contains=Фиал Галадриэли' Test.txt &&
			pycheck utf8 '--contains=charset=utf-8' dump.html &&
			pycheck utf8 obj-desc.spo artifact.spo mon-desc.spo \
				mon-info.spo &&
			pycheck prf "$top/tests/keys/output-files.prf" Test.prf) ||
			st=1
	done
	echo "the files of the two terminals:"
	for f in $OUTPUT_FILES; do
		if cmp -s "$CDIR/utf8-lib/user/$f" "$CDIR/koi8-lib/user/$f"; then
			echo "  $f: the same bytes"
		else
			echo "  $f: DIFFERENT"
			st=1
		fi
	done
	return $st
}

# The name Арагорн in the character set of the terminal, for -u.
aragorn() {
	case $1 in
	utf8) printf 'Арагорн' ;;
	koi8) printf '\341\322\301\307\317\322\316' ;;
	esac
}

filenames_one() {
	local t=$1 u lib=$CDIR/$1-lib
	u=$(aragorn "$t")
	# shellcheck disable=SC2046
	ptyrun "$t-birth" $(term "$t") --keys-file tests/keys/birth-aragorn.keys \
		--expect 'Сохранение... сделано.' \
		--keep-lib "$lib" -- -mgcu -n "-u$u" || return 1
	pycheck names "$lib" "save/$(id -u).Арагорн" user/дамп.txt \
		user/снимок.html &&
	(cd "$lib/user" &&
		pycheck utf8 '--contains=Имя    Арагорн' дамп.txt &&
		pycheck utf8 снимок.html) || return 1
	# Арагорн.prf: K is the character sheet; the last line is an error.
	printf 'A:C\nC:0:K\nZ:плохая строка\n' >"$lib/user/Арагорн.prf" &&
	# shellcheck disable=SC2046
	ptyrun "$t-load" $(term "$t") --lib "$lib" \
		--keys-file tests/keys/load-aragorn.keys \
		--expect "Не удалось загрузить 'Арагорн.prf'!" \
		--expect "Не удалось понять 'Z:плохая строка'" \
		--expect 'Имя    Арагорн' --expect 'Сохранение... сделано.' \
		-- -mgcu "-u$u"
}

check_filenames() {
	need_game || return 77
	both filenames_one
}

layout_one() {
	# shellcheck disable=SC2046
	ptyrun "$1" $(term "$1") --lib "$CDIR/lib" \
		--keys-file tests/keys/layout.keys \
		--expect '(Инвентарь)' --expect '{ш н Ё}' \
		--expect 'Сохранение... сделано.' -- -mgcu -uTest || return 1
	echo "$1 terminal:"
	pycheck screens tests/keys/layout.keys "$CDIR/$1.screens"
}

check_layout() {
	pycheck keymaps "$top" || return 1
	need_game || return 77
	lib_with_save "$CDIR/lib" || return 1
	both layout_one
}

stderr_one() {
	local t=$1
	case $t in
	utf8 | koi8)
		# shellcheck disable=SC2046
		ptyrun "$t" $(term "$t") --lib "$CDIR/empty" --timeout 20 \
			--expect "Не удалось открыть файл './lib/file/news.txt'" \
			-- -mgcu
		;;
	c)
		# No Cyrillic letters: the warning, Enter, then "?" for them.
		ptyrun c --locale C --encoding ascii --strict \
			--lib "$CDIR/empty" --timeout 20 --keys '\r' \
			--expect 'has no Cyrillic letters' \
			--expect "?? ??????? ??????? ???? './lib/file/news.txt'" \
			-- -mgcu
		;;
	esac
}

check_stderr() {
	need_game || return 77
	# An empty lib/: the game quits with a Russian message from plog().
	mkdir "$CDIR/empty" || return 1
	both stderr_one || return 1
	stderr_one c
}

# The installed game (task T8.1).  check_install builds and installs it
# in $CDIR/inst (bin/angband-ru, share/angband-ru/lib); install_one runs
# it in one terminal, with -du= in the lib copy of ptyrun.py, which has
# nothing else: everything that the game writes must be there.
install_one() {
	local t=$1 game=$CDIR/inst/bin/angband-ru
	# A new character, saved.  The data caches are made from lib/edit.
	# shellcheck disable=SC2046
	ptyrun "$t-birth" $(term "$t") --game "$game" --lib "$CDIR/empty" \
		--keys-file tests/birth-keys.txt \
		--expect 'Провалы Ангбэнда' --expect '3.0.5r-utf8' \
		--expect "$(walls "$t")" --expect 'Сохранение... сделано.' \
		--keep-lib "$CDIR/$t-1" -- -mgcu -n -uTest || return 1
	pycheck userdir "$CDIR/$t-1" "$(id -u)" &&
	tests/compare-raw.sh "$CDIR/$t-1/user/data" >"$CDIR/$t-raw.log" ||
		{ cat "$CDIR/$t-raw.log"; return 1; }
	tail -n 1 "$CDIR/$t-raw.log"
	# The savefile loads (the character sheet), then suicide (Q, y, @):
	# the tombstone, the high scores (v), Escape, and y to quit.
	# shellcheck disable=SC2046
	ptyrun "$t-death" $(term "$t") --game "$game" --lib "$CDIR/$t-1" \
		--keys '\p{3}\s' --keys C --keys '\e' --keys Q --keys y \
		--keys @ --keys '\p{2}v' --keys '\e' --keys '\e' --keys y \
		--expect 'Имя    Test' --expect 'Класс  Маг' \
		--expect 'самоубийством.' --expect 'Зал Славы' \
		--expect 'Test, Человек-Маг, уровень 1' \
		--expect 'Убит самоубийством в городе' \
		--keep-lib "$CDIR/$t-2" -- -mgcu -uTest || return 1
	# The data caches of the first run were used, not made again.
	pycheck userdir "$CDIR/$t-2" "$(id -u)" --scores &&
	pycheck mtimes "$CDIR/$t-1/user/data" "$CDIR/$t-2/user/data"
}

check_install_body() {
	local tree=$CDIR/tree prefix=$CDIR/inst stage=$CDIR/stage
	local list=$CDIR/files edit home st=0
	need_locales || return 77
	# The files of the tree that git knows: in the container (no .git in
	# the build directory) the list that tests/linux/run.sh copied.
	if git -C "$top" rev-parse --git-dir >/dev/null 2>&1; then
		git -C "$top" ls-files -z --cached --others --exclude-standard \
			>"$list" || return 1
	elif [ -n "${ANGBAND_TREE_FILES-}" ] && [ -f "$ANGBAND_TREE_FILES" ]; then
		cp "$ANGBAND_TREE_FILES" "$list" || return 1
	else
		skip "no list of the files of the tree (no git repository)"
		return 77
	fi
	mkdir "$tree" "$CDIR/empty" &&
	tar --null -T "$list" -cf - | tar -xpf - -C "$tree" || return 1

	# configure in a copy of the tree, make install with DESTDIR, then the
	# files are moved to where the program looks for them.
	if [ "$(uname -s)" = Darwin ]; then : "${CC:=gcc-16}"; export CC; fi
	echo "build: ./configure --enable-user-dirs --prefix=$prefix," \
		"make -j4, make install DESTDIR=$stage (log: build.log)"
	if ! (cd "$tree" && ./configure --enable-user-dirs --prefix="$prefix" &&
		make -j4 && make install DESTDIR="$stage") >"$CDIR/build.log" 2>&1; then
		tail -n 25 "$CDIR/build.log"
		echo "the build or make install failed"
		return 1
	fi
	if [ -e "$prefix" ]; then
		echo "make install wrote into $prefix, not into DESTDIR"
		return 1
	fi
	mv "$stage$prefix" "$prefix" || return 1
	if [ -n "$(find "$stage" ! -type d)" ]; then
		find "$stage" ! -type d
		echo "make install DESTDIR wrote other files (above)"
		return 1
	fi
	pycheck installed "$prefix" "$tree" "$list" || return 1

	# The installed files are read-only: writing there is an error.  The
	# game must not create the default user directory either.
	chmod -R a-w "$prefix" || return 1
	pycheck snapshot "$prefix" >"$CDIR/inst.before" || return 1
	home=$(python3 -c 'import os, pwd
print(pwd.getpwuid(os.getuid()).pw_dir)')/.angband/Angband-ru
	[ -e "$home" ] && home=

	both install_one || st=1

	# An update of the game: a new lib/edit/limits.txt that keeps the
	# modification time of its package, older than the data caches.  The
	# game must make limits.raw again, and only that.
	edit=$prefix/share/angband-ru/lib/edit
	echo "update: $edit/limits.txt replaced, with its old modification time"
	chmod u+w "$edit" &&
	cp -p "$edit/limits.txt" "$CDIR/limits.txt" &&
	rm -f "$edit/limits.txt" &&
	cp -p "$CDIR/limits.txt" "$edit/limits.txt" &&
	chmod a-w "$edit" || return 1
	pycheck snapshot "$prefix" >"$CDIR/inst.update" || return 1
	if [ -d "$CDIR/utf8-2" ]; then
		# shellcheck disable=SC2046
		ptyrun update $(term utf8) --game "$prefix/bin/angband-ru" \
			--lib "$CDIR/utf8-2" --timeout 30 --keys '\p{3}' --keys '^c' \
			--expect 'Провалы Ангбэнда' --keep-lib "$CDIR/utf8-3" \
			-- -mgcu -uTest &&
		pycheck mtimes "$CDIR/utf8-2/user/data" "$CDIR/utf8-3/user/data" \
			limits.raw &&
		tests/compare-raw.sh "$CDIR/utf8-3/user/data" >"$CDIR/update-raw.log" ||
			{ cat "$CDIR/update-raw.log"; st=1; }
		tail -n 1 "$CDIR/update-raw.log"
	else
		st=1
	fi

	# The install directory did not change (but for the update).
	if ! pycheck snapshot "$prefix" | diff "$CDIR/inst.update" - ||
		! sed '/limits\.txt$/d; /lib\/edit$/d' "$CDIR/inst.before" |
		diff - <(sed '/limits\.txt$/d; /lib\/edit$/d' "$CDIR/inst.update")
	then
		echo "the files in $prefix changed (above)"
		st=1
	else
		echo "the files in $prefix did not change"
	fi
	if [ -n "$home" ] && [ -e "$home" ]; then
		echo "the game created $home"
		st=1
	fi
	return $st
}

check_install() {
	local st
	check_install_body
	st=$?
	# Writable again, so that the work directory can be removed.
	[ -d "$CDIR/inst" ] && chmod -R u+w "$CDIR/inst"
	return $st
}

check_asm() {
	local clone=$CDIR/clone
	if [ -z "$opt_asm" ]; then
		skip "the check of task T1.2 only; --asm runs it"
		return 77
	fi
	if ! git rev-parse --verify --quiet "$ASM_NEW^{commit}" >/dev/null ||
		! git rev-parse --verify --quiet "$ASM_OLD^{commit}" >/dev/null; then
		skip "no git history with $ASM_NEW and $ASM_OLD"
		return 77
	fi
	# A clone with the files of ASM_NEW, all with the time of the commit
	# (git archive), so make does not remake configure or Makefile.in;
	# the index of ASM_NEW, so that git ls-files lists them.  Then the
	# tests/compare-asm.sh of that commit.
	git clone -q --no-checkout "$top" "$clone" &&
	git -C "$clone" archive "$ASM_NEW" | tar -xf - -C "$clone" &&
	git -C "$clone" reset -q "$ASM_NEW" || return 1
	(cd "$clone" && tests/compare-asm.sh "$ASM_OLD")
}

check_linux() {
	local st inner only out=() log=$WORK/linux.log
	if [ -z "$opt_linux" ]; then
		skip "--no-linux"
		return 77
	fi
	if ! command -v docker >/dev/null 2>&1; then
		skip "docker not found"
		return 77
	fi
	if ! docker info >/dev/null 2>&1; then
		skip "Docker does not run (on macOS: colima start)"
		return 77
	fi
	inner="tests/run-all.sh --no-linux"
	[ -n "$opt_quick" ] && inner="$inner --quick"
	# --only: the same checks, but for linux itself.
	only=$(echo ",$opt_only," | sed 's/,linux,/,/; s/^,*//; s/,*$//')
	[ -n "$only" ] && inner="$inner --only $only"
	if [ -n "$opt_keep" ]; then
		inner="$inner --keep \$OUT/run-all"
		out=(--out "$CDIR/out")
	fi
	tests/linux/run.sh ${out[@]+"${out[@]}"} -- "$inner"
	st=$?
	if [ $st != 0 ] && LC_ALL=C grep -aq -e 'bind source path does not exist' \
		-e 'does not see the repository' "$log"; then
		skip "the container does not see the repository $top" \
			"(Colima shares only the home directory)"
		return 77
	fi
	return $st
}

# ---------------------------------------------------------------------------
# Running the checks
# ---------------------------------------------------------------------------

# selected NAME: 0 if the check runs, 1 if --only leaves it out, 2 if
# --quick does.
selected() {
	if [ -n "$opt_only" ]; then
		case ",$opt_only," in
		*",$1,"*) ;;
		*) return 1 ;;
		esac
	fi
	if [ -n "$opt_quick" ]; then
		case " $(echo $QUICK_SKIP) " in
		*" $1 "*) return 2 ;;
		esac
	fi
	return 0
}

results=()
total_start=$SECONDS
failed=0

# record NAME RESULT SECONDS [NOTE]
record() {
	echo "$2" >"$WORK/$1.result"
	results+=("$(printf '%-8s %4d s  %-15s %s' "$2" "$3" "$1" "${4-}" |
		sed 's/ *$//')")
}

run_check() {
	local name=$1 fn log start st secs reason
	fn=check_${name//-/_}
	log=$WORK/$name.log
	CDIR=$WORK/$name
	mkdir -p "$CDIR" || exit 2
	rm -f "$WORK/skip-reason"
	start=$SECONDS
	say "$name ..."
	("$fn") >"$log" 2>&1 </dev/null
	st=$?
	secs=$((SECONDS - start))
	if [ $st = 77 ]; then
		reason=$(cat "$WORK/skip-reason" 2>/dev/null)
		say "$name: skipped: $reason"
		record "$name" skipped "$secs" "$reason"
	elif [ $st = 0 ]; then
		say "$name: ok ($secs s)"
		record "$name" ok "$secs"
	else
		failed=$((failed + 1))
		echo "---- the end of $name.log:"
		tail -n 25 "$log" | sed 's/^/  /'
		echo "----"
		say "$name: FAIL ($secs s)"
		record "$name" FAIL "$secs" "see $name.log"
	fi
	# The summary of the checks in the container.
	if [ "$name" = linux ] && [ $st != 77 ]; then
		sed -E -n '/^run-all: summary/,/^run-all: (OK|FAIL)/p' "$log" |
			LC_ALL=C grep -a '^  ' | sed 's/^/    linux: /' >"$WORK/linux.summary"
		while IFS= read -r line; do
			results+=("$line")
		done <"$WORK/linux.summary"
	fi
}

say "$(uname -s) $(uname -m), $(python3 --version 2>&1), tree $top"
say "work directory $WORK${opt_keep:+ (kept)}"

if [ -n "$opt_build" ]; then
	start=$SECONDS
	say "build ..."
	if [ "$(uname -s)" = Darwin ]; then : "${CC:=gcc-16}"; export CC; fi
	{
		if [ ! -f config.status ]; then
			echo "./configure (CC=${CC-})"
			./configure || exit 1
		fi
		make
	} >"$WORK/build.log" 2>&1
	st=$?
	warnings=$(LC_ALL=C grep -ac ': warning: ' "$WORK/build.log")
	if [ $st = 0 ]; then
		say "build: ok ($((SECONDS - start)) s, $warnings compiler warnings)"
		record build ok $((SECONDS - start)) "$warnings compiler warnings"
	else
		tail -n 25 "$WORK/build.log" | sed 's/^/  /'
		say "build: FAIL"
		record build FAIL $((SECONDS - start)) "see build.log"
		failed=$((failed + 1))
	fi
fi

if [ -x src/angband ] && [ -n "$(find src -maxdepth 1 \( -name '*.c' -o -name '*.h' \) \
	-newer src/angband 2>/dev/null)" ]; then
	say "warning: some sources are newer than src/angband; run make"
fi

for name in $ALL_CHECKS; do
	selected "$name"
	case $? in
	0) run_check "$name" ;;
	2) record "$name" skipped 0 "--quick" ;;
	esac
done

secs=$((SECONDS - total_start))
echo
say "summary ($(uname -s))"
printf '  %s\n' "${results[@]}"
if [ $failed = 0 ]; then
	say "OK: no check failed ($((secs / 60)) min $((secs % 60)) s)"
	status=0
else
	say "FAIL: $failed check(s) failed ($((secs / 60)) min $((secs % 60)) s)"
	status=1
fi
[ -n "$opt_keep" ] && say "logs and files in $WORK"
exit $status
