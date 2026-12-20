# Building Angband 3.0.5r-utf8 (Russian translation)

This is the Russian translation of Angband 3.0.5 (3.0.5r), converted
from KOI8-R to UTF-8.  It is built with `configure` and `make` as a
terminal (curses) program, on macOS and on Linux; nothing else is
supported (see "Unsupported ports").  How the game handles the
character sets is described in `ENCODING.md`, and how to publish a
release in `PUBLISHING.md`.

Contents:

- Requirements
- macOS
- Linux
- A fresh clone and the generated files
- Running the game
- Installing the game
- The macOS package
- The Ubuntu packages
- The release tarball
- The Fedora packages
- The AUR package
- The Homebrew formula
- The release script
- Compiler options
- Text in the C sources
- Unsupported ports
- Tests


## Requirements

- **GCC.**  The C sources are UTF-8, but the game keeps its text in
  memory in KOI8-R, so the string and character constants in the
  program must be KOI8-R bytes.  The game's sources are compiled with
  `-finput-charset=UTF-8 -fexec-charset=KOI8-R`: the first option names
  the character set of the C sources, the second one the character set
  of the constants in the program.  GCC accepts any character set that
  its iconv knows.  Clang accepts only UTF-8 there, so it cannot build
  the game.  `configure` checks that the compiler accepts these options
  and that with them the UTF-8 letter U+0430 (Cyrillic small a) becomes
  the KOI8-R byte 0xC1, and stops with an error if not.  Tested with GCC
  16.2 on macOS and GCC 14.2 on Debian 13.
- **ncurses with the wide-character functions** (ncursesw) and its
  headers.  `configure` takes the flags from `ncursesw6-config` (or
  `ncursesw5-config`) if there is one, as on Linux, or else links
  `-lncursesw` or `-lncurses`; the library must have `mvwaddnwstr()`
  and `get_wch()`.  Without such a library `configure` stops with an
  error: the curses front-end is the only one.
- **iconv(3).**  The game uses it to find its characters in the
  character set of a terminal whose `wchar_t` is not Unicode (the
  single-byte locales of macOS, such as `ru_RU.KOI8-R`; see
  `ENCODING.md`).  It is in the C library of glibc and in the system
  libiconv of macOS; `configure` adds `-liconv` where it is needed, and
  stops with an error if it finds no `iconv_open()`.
- `make` and a POSIX shell.
- **A terminal with a Cyrillic locale** to play: UTF-8, or KOI8-R and
  the other single-byte Cyrillic character sets (see "Running the
  game").
- Autoconf and Automake are **not** needed to build the game, only to
  change `configure.in`, `acinclude.m4` or a `Makefile.am` (see "A
  fresh clone and the generated files").
- The tests need Python 3.9 or newer and bash, and the Linux tests
  Docker (see "Tests").


## macOS

On macOS, `cc` and `gcc` are Apple clang.  Install GCC from Homebrew
and give it to `configure` in `CC`.  Homebrew names the program after
the version of GCC: `gcc-16` for GCC 16.  The ncurses of the macOS SDK
(Xcode or the Command Line Tools) is enough: it has the wide-character
functions, which its header declares when `_XOPEN_SOURCE_EXTENDED` is
defined, as `src/main-gcu.c` does.  iconv is the libiconv of the
system.

```
brew install gcc
CC=gcc-16 ./configure
make
```

A plain `./configure` takes clang and stops with an error that says
this.


## Linux

`configure` finds GCC by itself.  On Debian and Ubuntu, install the
compiler and the ncurses headers (`libncurses-dev` has ncursesw),
then build:

```
sudo apt-get install gcc make libncurses-dev
./configure
make
```

The build gives 9 compiler warnings, all in old code of the game, on
both systems (GCC 14 and 16): 7 `-Wdiscarded-qualifiers` and 2
`-Wpointer-to-int-cast`.


## A fresh clone and the generated files

`configure`, `aclocal.m4`, `src/autoconf.h.in` and the `Makefile.in`
files are generated, and they are kept in the repository.  They were
made by `autoreconf -fi` with Autoconf 2.73 and Automake 1.20.

git does not keep the modification times of files.  In a fresh clone
the files get the time of the checkout, in the order git writes them,
so `configure.in` may come out a fraction of a millisecond newer than
`configure`.  The Makefiles of Automake have rules that would then run
`aclocal`, `automake` and `autoconf` again (through the script
`missing`), and these rules want exactly the versions that made the
files.  On Debian, which has others, the build stopped with
`'aclocal-1.20' is missing on your system`; where they are installed,
the build changed the files in the repository.

So `configure.in` calls `AM_MAINTAINER_MODE`: by default the Makefiles
have no rules to remake the files of Autoconf and Automake, and
`./configure && make` works the same in a fresh clone as in a copy that
kept the modification times.  The instructions above need no
`autoreconf`.

After a change to `configure.in`, `acinclude.m4` or a `Makefile.am`,
remake the files by hand with these versions, and commit the generated
files together with the change:

```
autoreconf -fi
```

`./configure --enable-maintainer-mode` turns the rules on again; then
`make` remakes the files after such a change by itself.  Every
`Makefile.am` sets `AUTOMAKE_OPTIONS = foreign`, so the files that
these rules make are the same as those of `autoreconf -fi`.

`autoreconf -fi` with other versions of Autoconf and Automake changes
many lines of the generated files.  The Linux container of the tests
has other versions (Autoconf 2.72, Automake 1.17): they are there for
trying changes, not for committing their output.


## Running the game

`make` builds the program `src/angband`.  The game looks for its data
in `./lib/`, relative to the current directory (`DEFAULT_PATH` from
`configure`), so start it from the top directory of the tree:

```
src/angband
```

`make install` copies the program to the top directory, as `./angband`.
To install the game into the system, see "Installing the game".

- **The locale.**  The game takes the character set of the terminal
  from the locale of the environment (`LC_ALL`, `LC_CTYPE`, `LANG`).
  - In a UTF-8 locale, `ru_RU.UTF-8`, `en_US.UTF-8` or any other, the
    terminal must be set to UTF-8, which is the default of the
    terminals of macOS and Linux.
  - In a KOI8-R locale (`LC_ALL=ru_RU.KOI8-R src/angband`) the
    terminal must be set to KOI8-R.  On macOS the other single-byte
    Cyrillic locales work too, such as `ru_RU.CP1251` and
    `ru_RU.ISO8859-5`; there the box drawing characters that the locale
    does not show (the walls, the frames) are drawn as similar ASCII
    characters (`#`, `-`, `|`, `+`).  On Linux a locale must have been
    generated (`locale -a` lists them).
  - In a locale without Cyrillic letters, such as C or POSIX, the game
    prints a warning in English before it starts and waits for Enter;
    then the Russian letters are shown as `?`.
- **The options.**  `src/angband -h` lists them, for example `-n` (a
  new character), `-u<name>` (the savefile of `<name>`), `-g` (the
  pseudo-graphics mode of curses).  The options and the subopts of
  curses after `--` (such as `-b`) are as in the original game.
- **The files of the user.**  The game writes pref files, character
  dumps, HTML screenshots and spoilers into `~/.angband/Angband` in the
  home directory of the user (from the user database, not from `HOME`),
  and creates it at start-up if it is missing.  `-du=<directory>` puts
  these files elsewhere.
- **The files in `lib/`.**  The savefiles are `lib/save/<uid>.<name>`,
  the high scores `lib/apex/scores.raw`, and the data caches that the
  game makes at the first start `lib/data/*.raw`.  git ignores the last
  two.


## Installing the game

`configure --enable-user-dirs` builds the game for `make install`.
Every user has the files that the game writes in a directory of their
own, and the installed files are only read:

```
CC=gcc-16 ./configure --enable-user-dirs     # on Linux without CC
make
sudo make install
```

- **What is installed.**  The program as `$bindir/angband-ru`
  (`/usr/local/bin/angband-ru` by default), and the files of `lib/` that
  the game reads (`edit`, `file`, `help`, `info`, `pref`, `script`) in
  the lib folder, `$datadir/angband-ru/lib/`
  (`/usr/local/share/angband-ru/lib/`) by default.  `--with-libpath=DIR`
  sets another lib folder, which must be an absolute path; the program
  has it built in (`DEFAULT_PATH`).  The name `angband-ru` keeps the
  game apart from other versions of Angband, such as the `angband`
  package of Debian and Ubuntu; `--program-prefix`, `--program-suffix`
  or `--program-transform-name` give another name.  Nothing is setuid or
  setgid, `make install` changes no owner or group, and it makes no
  directories for the game to write into.  `make install DESTDIR=DIR`
  puts the files under `DIR` (for packages), and `make uninstall`
  removes them.
- **The user directory.**  `~/.angband/Angband-ru` in the home directory
  of the user who plays (from the user database, not from `HOME`), or
  the directory of `--with-user-dir=DIR`.  A leading `~` there is that
  home directory, so quote it for the shell: `--with-user-dir='~/.foo'`.
  The game writes there:

  | Files | Where |
  |---|---|
  | pref files, character dumps, HTML screenshots, spoilers | the user directory itself |
  | savefiles `<uid>.<name>` | `save/` |
  | high scores `scores.raw` | `apex/` |
  | data caches `*.raw` | `data/` |
  | bones files | `bone/` |

  At start-up, after it has read its options, the game creates the user
  directory with the directories above it that are missing (mode 0700)
  and these four subdirectories, and quits with an error if it cannot.
  `-du=<directory>` moves the user directory and the four
  subdirectories; then the default one is not created.  The tests run
  the installed game this way (see "Tests").  `~/.angband/Angband` is
  not used.  Each user has their own high scores.
- **The data caches.**  The game makes `data/*.raw` from `lib/edit/*.txt`
  at its first start, and makes a cache again when its text file is
  newer.  "Newer" is the modification time of the text file, as in the
  build in the tree, or its status change time (`st_ctime`): an update
  of the game (a package) may install a new text file with the
  modification time of the package, older than a cache that the game
  made before the update, but writing the file sets its status change
  time to the time of the update (`check_modification_date()` in
  `src/util.c`).
- In the source code this is `USE_USER_DIRS` (`src/config.h`), with
  `USER_DIR_PATH`; both come from `configure` through `src/autoconf.h`.
  `init_user_paths()` in `src/init2.c` sets the directories, and
  `create_user_paths()` in `src/main.c` creates them.
- Without `--enable-user-dirs` the game is built as before: it reads and
  writes `./lib/`.  `--with-setgid`, the multi-user installation of the
  original game with a shared `lib/` that a group may write, cannot be
  combined with it; it was not tested in this version.


## The macOS package

`packaging/macos/build-pkg.sh` makes an installer package for macOS
on Apple silicon, from the top of the git repository (built or not):

```
packaging/macos/build-pkg.sh
```

It writes `dist/angband-ru-3.0.5r-utf8-macos-arm64.pkg` (git ignores
`dist/`).  The package installs:

| File | What |
|---|---|
| `/usr/local/bin/angband-ru` | the program |
| `/usr/local/share/angband-ru/lib/` | the lib folder, as `make install` puts it |
| `/usr/local/share/angband-ru/readme.txt`, `history.txt`, `COPYING.eng` | the documents for the players and the license |
| `/usr/local/share/angband-ru/uninstall.sh` | removes the game |

- **The build.**  The script copies the files of a git revision (`HEAD`,
  or `--rev REV`) with `git archive` into a temporary directory and
  builds there, never in the working tree; changes that are not
  committed are not in the package (it says so).  It runs
  `./configure --enable-user-dirs --prefix=/usr/local
  --with-libpath=/usr/local/share/angband-ru/lib` with `CC=gcc-16`
  (or `$CC`), `make` and `make install DESTDIR=` (see "Installing the
  game"), then adds the documents and `uninstall.sh`.
- **macOS 11 or newer.**  The game is compiled and linked for macOS
  11.0, the first version for Apple silicon
  (`MACOSX_DEPLOYMENT_TARGET=11.0` and `-mmacosx-version-min=11.0`), so
  `otool -l` shows `minos 11.0` in `LC_BUILD_VERSION`.  It uses only
  libraries of the system (`otool -L`: `/usr/lib/libncurses.5.4.dylib`,
  `libiconv.2.dylib`, `libSystem.B.dylib`), nothing of Homebrew.  It was
  tested on macOS 26 only.  The script stops if any of this, the
  architecture (arm64 only) or the lib folder in the program is wrong.
- **The package.**  `pkgbuild` makes the component package (identifier
  `local.angband-ru`, version `3.0.5r-utf8`, every file owned by
  `root:wheel`, modes 755 and 644), and `productbuild` the package with
  the pages of the installer from `packaging/macos/`: the welcome page
  `welcome.html` in Russian (what is installed and where, `angband-ru`
  in Terminal, a UTF-8 or KOI8-R terminal, how to remove the game) and
  the license, `COPYING.eng`.  The distribution file `distribution.xml`
  allows only arm64 and macOS 11.0 or newer, on the startup disk.  The
  package has no scripts and is not signed: macOS opens it only after
  "Open Anyway" in System Settings (see `readme.txt`).
- **The payload without extended attributes.**  `pkgbuild` puts the
  extended attributes of the files into the payload, as AppleDouble
  files `._<name>`.  macOS adds the attribute `com.apple.provenance` to
  the files that some programs make, and it cannot be removed (`xattr
  -c` leaves it).  So the script makes the payload again, a cpio
  archive of the same files owned by `root:wheel`, and removes the
  `._` entries from the bill of materials of `pkgbuild`.
- **Removing the game.**  `sudo /usr/local/share/angband-ru/uninstall.sh`
  removes `/usr/local/bin/angband-ru` and `/usr/local/share/angband-ru`
  and forgets the package (`pkgutil --forget local.angband-ru`).  The
  user directories, `~/.angband/Angband-ru`, stay.
- **Options.**  `--prefix DIR` builds the same package for `DIR`
  instead of `/usr/local`, with the lib folder
  `DIR/share/angband-ru/lib` built into the program (then `--output
  FILE` is needed); `--keep DIR` keeps the work directory (the tree,
  `build.log`, the staged files); `--help` lists them.

The program of the package looks for its files in
`/usr/local/share/angband-ru/lib`, so it cannot run before it is
installed.  To try a package without installing it, build one for a
directory that does not exist yet and check it with
`packaging/macos/test-pkg.sh`:

```
T=$(mktemp -d)
packaging/macos/build-pkg.sh --prefix "$T/inst" --output "$T/test.pkg"
packaging/macos/test-pkg.sh "$T/test.pkg"
packaging/macos/test-pkg.sh dist/angband-ru-3.0.5r-utf8-macos-arm64.pkg
```

`test-pkg.sh` expands the package (`pkgutil --expand-full`) and checks
the distribution, the identifier, version and install location, the
owners and modes in the bill of materials, the files of the payload
(the same bytes as in the tree), and the program (arm64, `minos 11.0`,
the libraries, the lib folder).  For a package of a directory that does
not exist yet, it also copies the payload there, makes it read-only and
plays the program through `tests/ptyrun.py` with `-du=` in a UTF-8 and
a KOI8-R terminal: a new character (`tests/birth-keys.txt`), saved, and
loaded again.  Everything that the game writes must be in the `-du=`
directory (the data caches the same as `tests/ref-raw/`), the installed
files must not change, and `~/.angband/Angband-ru` must not be created.
Then `uninstall.sh` removes the files.  It takes about a minute.  The
package of `/usr/local` gets only the checks of the files.


## The Ubuntu packages

`packaging/ubuntu/build-deb.sh` makes the `.deb` packages for Ubuntu
22.04 and newer, for arm64 and amd64, from the top of the git
repository (built or not), on any machine where Docker runs (on macOS
Colima is enough):

```
packaging/ubuntu/build-deb.sh
```

It writes `dist/angband-ru_3.0.5r-utf8-1_arm64.deb` and
`dist/angband-ru_3.0.5r-utf8-1_amd64.deb` (git ignores `dist/`).  A
package installs:

| File | What |
|---|---|
| `/usr/games/angband-ru` | the program |
| `/usr/share/games/angband-ru/lib/` | the lib folder, as `make install` puts it |
| `/usr/share/doc/angband-ru/copyright` | the head of `packaging/ubuntu/copyright`, then `COPYING.eng` |
| `/usr/share/doc/angband-ru/changelog.Debian.gz` | `packaging/ubuntu/changelog` |
| `/usr/share/doc/angband-ru/changelog.gz`, `readme.txt.gz` | `history.txt` and `readme.txt` |

These are the places of the Debian policy for games.  The documents
are compressed, as the policy says (`zless` shows them).  Nothing is
setuid or setgid, and the package has no maintainer scripts: the game
writes only into the user directory, `~/.angband/Angband-ru` (see
"Installing the game").  The names `angband-ru` keep it apart from
the `angband` package of Ubuntu, so both can be installed.

- **The build environment.**  `packaging/ubuntu/Dockerfile` is Ubuntu
  22.04, the oldest release of the packages, with GCC 11, ncurses,
  `dpkg-dev` and `lintian`.  The script builds it as the image
  `angband-ru-deb:ARCH` (the first time it downloads Ubuntu packages,
  which takes minutes; about 550 MB for each architecture), and runs
  the build in a container of it.  A package built on 22.04 asks for the libraries of 22.04 or
  newer, so it installs on the later releases too.
- **amd64 on Apple silicon** runs through the qemu emulation that Colima
  registers for `linux/amd64` containers (`binfmt_misc`).  The build is
  then several times slower, but it uses the compiler, libraries and
  package tools of a real amd64 Ubuntu, and the build runs programs
  that it has just compiled (`src/lua/tolua` makes the Lua bindings),
  which a cross compiler could not.  On an amd64 machine arm64 is the
  emulated one.  The emulation is not perfect: the qemu 7.0 of Colima
  now and then crashes the compiler (a segmentation fault of `cc1`, or
  `configure` finding that GCC "cannot compile and link"; two of four
  amd64 builds once).  So the script runs `configure` and `make` up to
  three times, the second and third time without `-j`, and says so; a
  real error fails every time.
- **The image of an architecture.**  `ubuntu:22.04` is a multi-platform
  image, and the legacy builder of `docker build` (Docker without
  buildx, as with Colima) runs its `RUN` steps in the platform of the
  machine even with `--platform`.  So the script gives the Dockerfile
  the image of the architecture by its own digest
  (`ubuntu@sha256:...`, from `docker image inspect --platform`), and
  checks the architecture of the image it gets.  This needs the
  containerd image store, the default of Docker 29.  `docker pull` is
  not used: it fails where `~/.docker/config.json` names the credential
  helper of Docker Desktop and that is not installed (as on a Mac where
  Colima replaced Docker Desktop); a `docker build` of `FROM
  ubuntu:22.04` downloads the image instead.
- **The build.**  The container gets the files of a git revision
  (`HEAD`, or `--rev REV`, by `git archive`) and the script on its
  standard input, and gives the package and the logs back on its
  standard output, so the repository is not mounted; changes that are
  not committed are not in the package.  It runs `./configure
  --enable-user-dirs --prefix=/usr --bindir=/usr/games
  --with-libpath=/usr/share/games/angband-ru/lib` with the flags of
  `dpkg-buildflags` (the defaults of Ubuntu packages, with
  `hardening=+all`: `-O2 -flto`, `_FORTIFY_SOURCE=2`, the stack
  protector, `-z relro -z now`), `make` and `make install DESTDIR=`, and
  strips the program as `dh_strip` does.  With these flags GCC gives 13
  warnings: the 9 of every build and 4 more of `_FORTIFY_SOURCE` (two
  unused results of `wctomb()` in `src/z-koi8.c`, one of `write()` in
  `src/main-gcu.c`, and a `sprintf()` in the debug commands of
  `src/wizard2.c`).
- **The control file.**  `packaging/ubuntu/control` has the fields of
  the package, as in a Debian source package, and
  `packaging/ubuntu/changelog` the version (`3.0.5r-utf8-1`: the
  version of the game, `VERSION_LABEL` in `src/defines.h`, and the
  revision of the package; the script stops if they differ).
  `dpkg-shlibdeps` finds the dependencies of the program, `libc6 (>=
  2.34), libncursesw6 (>= 6), libtinfo6 (>= 6)`, and `dpkg-gencontrol`
  writes `DEBIAN/control` with them; `dpkg-deb --root-owner-group -Zxz`
  builds the package, every file owned by root.  The Maintainer in both
  files is a placeholder address (`example.invalid`), which the files
  in git keep: `--maintainer "NAME <ADDRESS>"` puts another one into
  the copies of the files in the container (the `Maintainer` field and
  the trailer line of every changelog entry, and so the
  `changelog.Debian.gz` of the package), as `make-release.sh` does (see
  "The release script").
- **lintian** checks each package in the container (lintian 2.114 of
  22.04), and the build fails if it finds an error.  It leaves two
  warnings: `initial-upload-closes-no-bugs` (the changelog closes no
  Debian bug, as the package is not in Debian) and `no-manual-page`
  (the game has no manual page; `angband-ru -h` lists the options), and
  the notes `package-contains-documentation-outside-usr-share-doc`
  (the help and data files of the game in its lib folder) and, for
  arm64 only, `spelling-error-in-binary` (`BIZZARE`, a name in the code
  of the original game).
- **Options.**  `--arch ARCH` builds only `arm64` or `amd64`; `--rev
  REV` another git revision; `--outdir DIR` writes the packages into
  `DIR` instead of `dist/`; `--maintainer` as above; `--keep DIR` keeps
  the logs (the build log and the output of lintian for each
  architecture); `--help` lists them.  The build takes under a minute natively and about four
  minutes under emulation, plus the images the first time (some ten
  minutes natively, twenty under emulation).

`packaging/ubuntu/test-deb.sh` checks the packages in clean Ubuntu
containers, `ubuntu:22.04` and `ubuntu:24.04` (or the releases of
`--release`), of the architecture of each package:

```
packaging/ubuntu/test-deb.sh dist/angband-ru_3.0.5r-utf8-1_*.deb
```

For each package and release it checks the fields and the files of the
package (`dpkg-deb -I`, `-c`: owners, modes, paths, the lib folder the
same as `lib/` of the tree, the documents), installs it with `apt-get
install ./PACKAGE` (which also installs the libraries it depends on:
the images have them all, so the script removes `libncursesw6`, and
`procps` that needs it, first),
checks it with `dpkg --verify` and `ldd`, and plays it as an ordinary
user through `tests/ptyrun.py`: in a KOI8-R terminal with `-du=`, and
in a UTF-8 terminal with the default user directory
`~/.angband/Angband-ru`, a new character (`tests/birth-keys.txt`),
saved, loaded again and saved.  The savefile, the high scores and the
data caches (the same as `tests/ref-raw/`) must be in the user
directory, and no other file of the container may change.  Then
`apt-get remove angband-ru` must remove every file of the package and
leave the user directory.  The containers need the network (for
`apt-get`); `docker run --platform` takes the image of the
architecture of the package from `ubuntu:REL` (downloaded the first
time by a `docker build`, as above).  The Docker images of Ubuntu are
minimized: dpkg leaves out the files of `/usr/share/doc`
(`/etc/dpkg/dpkg.cfg.d/excludes`), so the script removes that rule
first.  A package of a foreign architecture runs through emulation
with `ptyrun.py --delay 2`.  The four tests take ten minutes or more,
most of it `apt-get` (python3 and the locales for the games).


## The release tarball

The packages for Fedora, Arch Linux (the AUR) and Homebrew are built
from a source tarball of the release, not from the git repository; the
last two build the game on the machine of the user, from the published
tarball.
`packaging/release/make-tarball.sh` makes it, from the top of the git
repository:

```
packaging/release/make-tarball.sh            # HEAD
packaging/release/make-tarball.sh --rev v1   # a tag or another revision
```

It writes `dist/angband-ru-3.0.5r-utf8.tar.gz` (`--outdir DIR` writes
into `DIR` instead), with the files of the revision in the directory
`angband-ru-3.0.5r-utf8/`, and prints the path, the size and the
SHA-256 (the last line as `sha256sum` prints it).  The version in the
names is `VERSION_LABEL` of `src/defines.h` in that revision.

- **What is in it.**  `git archive` of the revision: exactly the files
  that git tracks there (changes that are not committed are not in it;
  the script says so), all with the time of the commit, owned by root,
  with the modes 644 and 755, and the commit id in a pax header.  The
  tree is the same as a fresh clone, and it builds the same way:
  `./configure && make`, or `./configure --enable-user-dirs && make &&
  make install` (see "A fresh clone and the generated files" and
  "Installing the game").
- **Reproducible.**  git compresses the tarball itself (its internal
  gzip, which leaves the time and the name out of the gzip header), so
  two runs for the same revision give the same bytes, and the SHA-256
  in the recipes of the packages stays right.  The bytes depend only on
  the revision and on the zlib of git; another git may compress
  differently, but `gzip -dc` gives the same tar.  Publish this file in
  the release, not the archive that GitHub makes of a tag, whose bytes
  are not under your control.

### The versions in the packages

The version of the game is `3.0.5r-utf8`.  It is the version of the
`.pkg`, the name of the tarball and its directory, and, with the
revision of the package, the version of the `.deb`
(`3.0.5r-utf8-1`).  The `Version` of an RPM cannot contain `-` (it
separates the version from the release), and neither can the `pkgver`
of an Arch package.  Both packages use `3.0.5r_utf8`: the same with
`_` in place of `-`.  Both formats allow `_`, and both compare it as
a separator, like `.`, so a later version such as `3.0.5r_utf8.1`
sorts after it.  The other characters that RPM allows have a meaning:
`~` sorts before the version without it (a pre-release), and `^` is a
snapshot after it.  The file name of the RPM is then
`angband-ru-3.0.5r_utf8-1.fc44.x86_64.rpm`, that of the Arch package
`angband-ru-3.0.5r_utf8-1-x86_64.pkg.tar.zst`; the spec file keeps the
version of the game as `srcversion` for the tarball, the PKGBUILD as
`_srcver`.

### Rendering the recipes

The recipes of the packages that users build from the published
tarball, the `PKGBUILD` of the AUR package (see "The AUR package") and
the formula of Homebrew (see "The Homebrew formula"), and the spec file
of the Fedora packages, are templates in git: the address of the
tarball, the home page and the maintainer are placeholders
(`example.invalid`), and the SHA-256 of the tarball is not there (a
file in the tarball cannot carry the checksum of the tarball).  `packaging/release/render.sh` writes the copies to
publish into `dist/release/`, from the top of the git repository:

```
packaging/release/render.sh \
    --url-base https://github.com/USER/angband-ru/releases/download \
    --homepage https://github.com/USER/angband-ru \
    --maintainer 'Your Name <you@example.org>'
```

- **The tarball.**  The script makes the release tarball of `HEAD` in
  `dist/` first (`--rev REV` another revision; `--tarball FILE` uses a
  tarball that is already there, such as the published one), and takes
  the templates from the tarball, so that what it renders belongs to
  the revision of the tarball.  The tarball must be published as
  `URL-BASE/<version>/<tarball>`: above,
  `.../releases/download/3.0.5r-utf8/angband-ru-3.0.5r-utf8.tar.gz`,
  which on GitHub is the file `angband-ru-3.0.5r-utf8.tar.gz` of the
  release with the tag `3.0.5r-utf8`.
- **What it writes.**  `dist/release/aur/PKGBUILD`, the template with
  the maintainer, `url`, the address in `source` and the SHA-256 in
  `sha256sums`, and `dist/release/aur/.SRCINFO`, what `makepkg
  --printsrcinfo` says of it (the AUR wants both).  makepkg runs in a
  container of `archlinux:latest` for `linux/amd64` (Arch Linux has
  official images only for x86_64; on Apple silicon through
  emulation), as the user `nobody` (makepkg does not run as root),
  without the network; the first time `docker build` downloads the
  image (about 580 MB).  The script checks that the `.SRCINFO` has the
  address, the SHA-256, the home page and the version (`pkgver`), and
  prints the SHA-256 of what it wrote.  It also writes
  `dist/release/homebrew-tap/Formula/angband-ru.rb`, the formula with
  `homepage`, the address in `url` and the SHA-256 in `sha256` (a
  formula names no maintainer), and checks these lines and that the
  `version` of the formula is that of the tarball (and, if there is a
  `ruby`, its syntax); `homebrew-tap/` is the content of the git
  repository of the tap.  And it writes
  `dist/release/fedora/angband-ru.spec`, the spec file with the home
  page in `URL`, the address in `Source0` and the maintainer in the
  head line of each `%changelog` entry that has the placeholder (a `%`
  in an address becomes `%%`); `build-rpm.sh --spec` builds with it
  (see "The Fedora packages").  The formula and the spec file are
  rendered first and need no container.  `--outdir DIR` writes into
  `DIR` instead of `dist/release/`.
- **The placeholders** are the defaults:
  `https://example.invalid/angband-ru/releases`,
  `https://example.invalid/angband-ru` and `angband-ru packagers
  <angband-ru@example.invalid>`.  Files rendered with them are for the
  tests (the script says so), not for publishing.  The values must not
  contain quotes, `$`, `` ` `` or `\`, the addresses no spaces, and the
  maintainer no `%` (RPM would take it for a macro).


## The Fedora packages

`packaging/fedora/build-rpm.sh` makes the RPM packages for Fedora 44
and newer, for x86_64 and aarch64, from the release tarball, on any
machine where Docker runs (on macOS Colima is enough):

```
packaging/fedora/build-rpm.sh
```

It makes the release tarball of `HEAD` (`--rev REV` another revision;
see "The release tarball") in `dist/`, then builds from it and writes
`dist/angband-ru-3.0.5r_utf8-1.fc44.aarch64.rpm`,
`dist/angband-ru-3.0.5r_utf8-1.fc44.x86_64.rpm` and the source package
`dist/angband-ru-3.0.5r_utf8-1.fc44.src.rpm`.  `--tarball FILE` builds
from a tarball that is already there, such as the published one.  A
package installs:

| File | What |
|---|---|
| `/usr/bin/angband-ru` | the program |
| `/usr/share/angband-ru/lib/` | the lib folder, as `make install` puts it |
| `/usr/share/doc/angband-ru/readme.txt`, `history.txt` | the documents (`%doc`) |
| `/usr/share/licenses/angband-ru/COPYING.eng` | the license (`%license`) |
| `/usr/lib/.build-id/xx/...` | the build-id link of the program, as in every Fedora package |

These are the places of the Fedora packaging guidelines: Fedora has no
`/usr/games`, and games install their programs in `%{_bindir}` and
their data in `%{_datadir}/<name>`.  Nothing is setuid or setgid, and
the package has no scriptlets: the game writes only into the user
directory, `~/.angband/Angband-ru` (see "Installing the game").

- **The spec file.**  `packaging/fedora/angband-ru.spec` is the one in
  the tarball; `build-rpm.sh` takes it from there, so the packages are
  made from the tarball alone.  It is a template: `Source0`, `URL` and
  the name in `%changelog` are placeholders (`example.invalid`), and
  the script gives rpmbuild the Packager `angband-ru packagers
  <angband-ru@example.invalid>` (Fedora does not want a `Packager` tag
  in the spec file).  For a release, `--spec FILE` builds with the spec
  file that `render.sh` writes with the real values (see "Rendering the
  recipes"); the script checks that it is the spec file of the tarball
  but for these lines.  `--maintainer "NAME <ADDRESS>"` gives another
  Packager.  `make-release.sh` passes both (see "The release script").  rpmbuild needs only the tarball under the name at
  the end of `Source0`.  The spec runs `%configure --enable-user-dirs
  --with-libpath=/usr/share/angband-ru/lib`, with
  `--program-transform-name` for the name `angband-ru`: `%configure`
  passes an empty `--program-prefix`, and then `configure` keeps the
  name `angband`.  `BuildRequires` are gcc, make and ncurses-devel.
- **The license.**  `License: LicenseRef-Moria-Angband AND MIT AND
  LicenseRef-Tolua`.  The Moria/Angband license of `COPYING.eng` allows
  copying and distribution only for educational, research and not for
  profit purposes; SPDX has no identifier for it, so it is a
  `LicenseRef-` of its own.  The program also has Lua 5.0.1 (MIT) and
  tolua (`LicenseRef-Tolua` in the license list of Fedora) of
  `src/lua` in it.  Fedora does not accept the Moria/Angband license, so
  the package cannot be in Fedora or in Copr: it is a file to
  download and install.
- **Fedora 44 for both releases.**  Fedora supports two releases at a
  time; now they are 45 (`fedora:latest`) and 44.  The packages are
  built on the older one, Fedora 44 (`--fedora N` another), so they
  ask for the libraries of 44 or newer (`libc.so.6`,
  `libncursesw.so.6`, `libtinfo.so.6`, found by rpmbuild), and the same
  package installs and runs on 44 and 45 (`test-rpm.sh` checks both).
  The `.fc44` in the release says where it was built.  When Fedora 44
  reaches its end of life, build on 45 and test on 45 and 46.
- **The build environment.**  `packaging/fedora/Dockerfile` is Fedora
  44 with `rpm-build` (and with it the Fedora macros and compiler
  flags), GCC, ncurses-devel and `rpmlint`.  The script builds it as the
  image `angband-ru-rpm:f44-ARCH` for each architecture (the first time
  it downloads Fedora packages; about 900 MB each), from the image of
  `fedora:44` of that architecture by its digest, as for the Ubuntu
  packages (see there).  The container gets the tarball and the script
  on its standard input, without the network, and gives the packages
  and the logs back on its standard output.
- **The build.**  `rpmbuild -ba` with the Fedora flags (`-O2 -flto`,
  `_FORTIFY_SOURCE=3`, the stack protector, `-z relro -z now`, and
  `-Wall`, so GCC gives about 25 warnings, most of them of the original
  code and of Lua).  find-debuginfo strips the program and makes the
  debuginfo and debugsource packages; they are kept only with `--keep
  DIR`.  The source package is the one of the first architecture
  built.
- **x86_64 on Apple silicon** runs through the qemu emulation of
  Colima, as the amd64 Ubuntu package does, with up to six tries of
  rpmbuild (three natively): the qemu 7.0 of Colima crashes about one
  process in fifty (mostly the compiler: a segmentation fault of
  `cc1`), and a build runs hundreds, so tries fail often.  A crash in a
  test program of `configure` does not always stop the build: it can
  change what `configure` finds (once ncursesw without its
  wide-character functions, once `struct tm` in `sys/time.h`), and the
  build goes on with that.  So the script builds the native
  architecture first and gives its results of `configure` (the
  `checking ...` lines of the log, without the names of the
  architectures and the checks that measure time) to the emulated
  build, which counts as failed if its results differ.  To build only
  the emulated architecture, give it the results of a native build with
  `--configure-ref FILE` (`configure-ARCH.txt` of `--keep`); without
  them the script says that it cannot compare.  GNU tar 1.35 of Fedora
  cannot unpack a file below a directory under this qemu ("Cannot open:
  Function not implemented"), so there `%prep` and rpmlint unpack with
  `bsdtar` (the script finds this out by itself and says so), and the
  input of the container is a tar archive without directories.
- **rpmlint** checks the spec file and the packages in the container,
  with the configuration of Fedora, and the build fails if it finds an
  error.  It leaves warnings: `invalid-license
  LicenseRef-Moria-Angband` (the license is not in the list of Fedora,
  see above), `no-manual-page-for-binary` (the game has no manual page;
  `angband-ru -h` lists the options), and `no-%check-section` (the game
  is interactive; `test-rpm.sh` plays it).
- **Options.**  `--arch ARCH` builds only `aarch64` or `x86_64`; `--rev
  REV` or `--tarball FILE` as above; `--spec FILE` and `--maintainer`
  as above; `--fedora N` builds on Fedora N;
  `--outdir DIR` writes the tarball and the packages into `DIR` instead
  of `dist/`; `--keep DIR` keeps the logs (the rpmbuild log, the output
  of rpmlint and the results of `configure` for each architecture) and
  the debuginfo packages; `--configure-ref FILE` as above; `--help`
  lists them.  The build takes about a minute natively and four
  minutes under emulation, four more for every try again (once three
  tries took thirteen minutes), plus the images the first time (a few
  minutes each).

`packaging/fedora/test-rpm.sh` checks the packages in clean Fedora
containers, `fedora:44` and `fedora:45` (or the releases of
`--fedora`), of the architecture of each package:

```
packaging/fedora/test-rpm.sh dist/angband-ru-3.0.5r_utf8-1.fc44.*64.rpm
```

For each package and release it checks the fields, the dependencies
and the files of the package (`rpm -qip`, `-qlpv`: owners, modes,
paths, `%doc` and `%license`), lets dnf resolve the package in an
empty installroot (it must pull glibc and ncurses-libs from the Fedora
repositories; the images have them already, since bash needs them),
installs it with `dnf install ./PACKAGE` (with the documents: the
images set `tsflags=nodocs`), checks it with `rpm -V`, the lib folder
against `lib/` of the tree, and `ldd`, and plays it as an ordinary
user through `tests/ptyrun.py`, as `test-deb.sh` does: in a KOI8-R
terminal with `-du=`, and in a UTF-8 terminal with the default user
directory `~/.angband/Angband-ru`.  The locales come from
`glibc-langpack-ru`, and a KOI8-R terminal also needs
`glibc-gconv-extra`, the package with the KOI8-R converter of glibc:
without it the C library cannot write a character in that locale, and
the game, as any program, shows `?` for every Russian letter.  The
package does not require it (a UTF-8 terminal does not need it);
`readme.txt` tells the players of KOI8-R to install both.  The
savefile, the high scores and the data caches (the same as
`tests/ref-raw/`) must be in the user directory, and no other file of
the container may change.  Then `dnf remove angband-ru` must remove
every file of the package and leave the user directory.  The
containers need the network (for dnf).

A package of a foreign architecture (x86_64 on Apple silicon) runs
through the qemu 7.0 of Colima, with `ptyrun.py --delay 2`, and two
things of Fedora do not work there.  GNU tar cannot unpack a file below
a directory, so the script unpacks the files of the tree member by
member (`tar -xO`).  And the glibc of Fedora 44 and 45 (2.42 and newer)
sets the terminal with the ioctls `TCGETS2` and `TCSETS2`, which this
qemu does not know: every `tcgetattr()` fails with "Function not
implemented", curses cannot switch the terminal to raw mode, and the
game reads no key (a real x86_64 machine has no such problem; the
Ubuntu images, with an older glibc, have none either).  So where
`tcgetattr()` fails, the script installs gcc, builds a small shim with
`tcgetattr()` and `tcsetattr()` over the older ioctls `TCGETS` and
`TCSETS` (`make_shim` in the script), gives it to the games with
`LD_PRELOAD`, and says so.  The test of an x86_64 package takes
about ten minutes for each release this way, an aarch64 package
under two minutes.


## The AUR package

Arch Linux users build the game themselves, from the AUR (the Arch User
Repository).  The AUR keeps only the recipe, a `PKGBUILD` with its
`.SRCINFO`: makepkg on the machine of the user downloads the release
tarball, checks its SHA-256, builds the game and makes the package,
and pacman installs it.  `packaging/arch/PKGBUILD` is the template, and
`packaging/release/render.sh` writes the files to publish,
`dist/release/aur/PKGBUILD` and `.SRCINFO` (see "Rendering the
recipes").  The package, `angband-ru-3.0.5r_utf8-1-x86_64.pkg.tar.zst`
(or `-aarch64`), installs:

| File | What |
|---|---|
| `/usr/bin/angband-ru` | the program |
| `/usr/share/angband-ru/lib/` | the lib folder, as `make install` puts it |
| `/usr/share/doc/angband-ru/readme.txt`, `history.txt` | the documents |
| `/usr/share/licenses/angband-ru/COPYING.eng`, `LICENSE-Lua`, `LICENSE-tolua` | the licenses |

These are the places of the Arch packaging guidelines: programs in
`/usr/bin` (Arch has no `/usr/games`), data in `/usr/share/<name>`,
licenses in `/usr/share/licenses/<name>`.  Nothing is setuid or
setgid, and the package has no install script: the game writes only
into the user directory, `~/.angband/Angband-ru` (see "Installing the
game").

- **The PKGBUILD.**  `pkgname=angband-ru`, `pkgver=3.0.5r_utf8` (see
  "The versions in the packages"), `arch=('x86_64' 'aarch64')`,
  `depends=('glibc' 'ncurses')` (namcap finds these two in the
  program), no `makedepends`: GCC and make are in `base-devel`, which
  every AUR build has.  `build()` runs `./configure --prefix=/usr
  --enable-user-dirs --with-libpath=/usr/share/angband-ru/lib` and
  `make` with the flags of `/etc/makepkg.conf` (`-O2`,
  `_FORTIFY_SOURCE=3`, `-z now`, LTO and others; GCC gives about 12
  warnings, of the original code and of Lua); `package()` runs `make
  install DESTDIR=` and installs the documents and the licenses.
  makepkg strips the program, and with the option `debug` of the
  default `makepkg.conf` it makes the package `angband-ru-debug` too.
- **The license.**  `license=('LicenseRef-Moria-Angband' 'MIT'
  'LicenseRef-Tolua')`, as the `License` of the RPM (see "The Fedora
  packages").  Arch Linux uses SPDX identifiers: namcap calls the old
  `custom` an error ("not a valid SPDX license identifier"), and wants a
  license file below `/usr/share/licenses/angband-ru/` for each
  identifier that is not a common license (MIT is not one: its text
  names the copyright holder).  So the package installs `COPYING.eng`,
  and the notices of Lua 5.0.1 (the end of `src/lua/lua.h`) and of
  tolua (the head of `src/lua/tolua.h`) as `LICENSE-Lua` and
  `LICENSE-tolua`; the sources have no files of their own for them.
- **namcap** finds no error in the PKGBUILD and the package.  It warns
  `Potential non-FHS info page
  (usr/share/angband-ru/lib/info/RusSyntax.txt)`: `lib/info` is a
  folder of the game (the rules of the Russian grammar of its texts),
  not GNU info pages.  In `angband-ru-debug` it calls the link of the
  build-id to `/usr/bin/angband-ru` broken, because the program is in
  the other package.
- **Installing** from the AUR is `yay -S angband-ru` (or `paru`), or by
  hand `git clone https://aur.archlinux.org/angband-ru.git`, then
  `makepkg -si` in it (`readme.txt` tells the players).

`packaging/arch/test-arch.sh` checks the rendered PKGBUILD with the
release tarball in an Arch Linux container:

```
packaging/release/render.sh
packaging/arch/test-arch.sh
```

(`test-arch.sh DIR` takes the `PKGBUILD` and `.SRCINFO` of `DIR`, and
the tarball of the name in their `source` from `DIR` or `dist/`, or
`--tarball FILE`; the SHA-256 must be that of the PKGBUILD.)  The
container has no network: the tarball lies next to the PKGBUILD under
the name of `source`, so makepkg must find it, download nothing and
check its SHA-256 ("Passed").  The script checks that `makepkg
--printsrcinfo` gives the `.SRCINFO`, runs namcap on the PKGBUILD,
builds the package with `makepkg -s` as an ordinary user, runs namcap
on the packages (an error fails the test, but for the build-id link of
the debug package), checks `.PKGINFO` and the files of the package
(owners, modes, paths), installs it with `pacman -U` and checks it
with `pacman -Qkk`, compares the lib folder, the documents and
`COPYING.eng` with the tarball, and plays the game as an ordinary user
through `tests/ptyrun.py` (from the tarball), as `test-rpm.sh` does: in
a KOI8-R terminal with `-du=`, and in a UTF-8 terminal with the
default user directory `~/.angband/Angband-ru`.  The savefile, the
high scores and the data caches (the same as `tests/ref-raw/`) must be
in the user directory, and no other file of the container may change.
Then `pacman -R angband-ru` must remove every file of the package and
leave the user directory.  `--keep DIR` keeps the logs (of makepkg,
namcap, pacman and the games) and the packages.

- **The image.**  `packaging/arch/Dockerfile` is `archlinux:latest`
  with `base-devel`, `namcap`, `python`, `diffutils` and the locales
  `ru_RU.UTF-8` and `ru_RU.KOI8-R` (the glibc of Arch has the KOI8-R
  converter).  The script builds it as `angband-ru-aur:x86_64` (the
  first time it downloads Arch packages, a few minutes; about 1.5 GB),
  from the image of `linux/amd64` by its digest, as for the other
  packages.  The Arch image leaves out documents and locale data
  (`NoExtract` in `/etc/pacman.conf`); the Dockerfile removes these
  lines, so that pacman installs the documents of the package as on a
  real system, and installs glibc again for the locales.  pacman
  downloads in a sandbox restricted with seccomp, which qemu does not
  support, so the Dockerfile runs it with `--disable-sandbox`.
- **Only x86_64 is tested.**  Arch Linux has no official image for
  aarch64 (Arch Linux ARM is a separate project), so the aarch64 build
  of the PKGBUILD is not tested; it is the same `configure` and `make`
  as on x86_64 and as in the aarch64 packages for Ubuntu and Fedora.
- **x86_64 on Apple silicon** runs through the qemu 7.0 of Colima, as
  the x86_64 RPM does, with the same troubles, here worse: the
  compiler of Arch Linux (GCC 16, with `-g` and LTO) crashes often
  under this qemu (a segmentation fault of `cc1`, `lto1` or the `gcc`
  driver; once four builds of five in a row, once eight).  So under
  emulation the build gets a wrapper of `gcc` in its `PATH` that runs
  `/usr/bin/gcc` again, up to five times, when it dies of a signal or
  ends with the status 4 of an internal compiler error (a real error
  of the code ends with 1, every time); the script counts these
  crashes.  makepkg itself runs up to eight times (natively three),
  after a failure with `makepkg -e`, which goes on in the `src/` of the
  try before.  A crash in a test program of `configure` can change
  what it finds without stopping the build (seen: ncursesw "without
  wide char support", no `mkdir`); there is no native build of Arch
  Linux to compare with here (the RPM build compares with its native
  aarch64 build), so `configure` runs once more in the built tree
  (`config.status --recheck`, with the options, the flags and the
  wrapper of the build).  Each try runs `configure` (`build()` of the
  PKGBUILD), and a try with `-e` keeps the objects of the tries before
  it, so the package is made of what every run of `configure` since the
  last clean `src/` (`makepkg -C`) found: the results of each of these
  runs must be those of the run in the built tree, or the build counts
  as failed too, and the next try starts from a clean `src/` (a run of
  `configure` that did not finish wrote nothing the build uses and is
  left out).  The script resumes with `-e` rather than start from a
  clean `src/` after every failure: most failures come at the final
  link, after all the objects are made (there `lto-wrapper` runs
  `/usr/bin/gcc` itself, not the wrapper), a build from a clean `src/`
  takes four minutes or more here, and the check of every run of
  `configure` covers the objects that are kept.  The compiler warnings
  that the script reports are those of all these tries (about 12; a
  file whose compiler crashed after its warnings counts them twice).
  The glibc of Arch is newer than 2.42, so the games get the shim of
  `tcgetattr()` with `LD_PRELOAD` (see "The Fedora packages").  The
  test takes about twenty minutes this way (a build is four minutes or
  more, a failed one included), and a few minutes on an x86_64 machine.


## The Homebrew formula

Homebrew users build the game themselves, from a tap: a git repository
of formulae of the publisher.  homebrew-core, the repository of
Homebrew itself, takes only software under an open source license, and
the license of the game is not one (see the license below).  A formula
is a Ruby recipe: `brew install` downloads the release tarball, checks
its SHA-256, builds the game on the machine of the user and installs it
into the Cellar of Homebrew, with links into its prefix.
`packaging/homebrew/angband-ru.rb` is the template, and
`packaging/release/render.sh` writes the formula to publish,
`dist/release/homebrew-tap/Formula/angband-ru.rb` (see "Rendering the
recipes").  The directory `homebrew-tap/` is the content of the tap
repository, which must be named `homebrew-<name>`, for example
`github.com/USER/homebrew-angband-ru`; then the users run

```
brew tap USER/angband-ru
brew install USER/angband-ru/angband-ru
```

The formula installs (`$(brew --prefix)` is `/opt/homebrew` on Apple
silicon, `/usr/local` on Intel Macs):

| File | What |
|---|---|
| `$(brew --prefix)/bin/angband-ru` | the program, a link into the Cellar |
| `$(brew --prefix angband-ru)/share/angband-ru/lib/` | the lib folder, as `make install` puts it |
| `$(brew --prefix angband-ru)/readme.txt`, `history.txt`, `COPYING.eng` | the documents and the license |

- **The formula.**  `version "3.0.5r-utf8"` is given, because Homebrew
  takes `8` for the version from the name of the tarball;
  `depends_on "gcc" => :build`, `uses_from_macos "ncurses"` (the
  ncurses of macOS; on Linux the formula `ncurses`) and `fails_with
  :clang`.  With that, Homebrew compiles with the GCC of the formula
  `gcc` (now `gcc-16`): its compiler selector tries clang, which the
  formula refuses (`-fexec-charset`, see "Requirements"), then the
  `gcc-N` programs, the version of the formula `gcc` first.  `install`
  runs `./configure` with `std_configure_args` (`--prefix=` the keg
  in the Cellar, and others) and `--enable-user-dirs
  --with-libpath=#{pkgshare}/lib`, then `make` and `make install`
  (see "Installing the game").  Homebrew copies `readme.txt`,
  `history.txt` and `COPYING.eng` from the top of the tree into the
  keg by itself.  The program uses only libraries of the system
  (`otool -L`: `libncurses`, `libiconv`, `libSystem` in `/usr/lib`),
  so GCC is needed only to build it.  The compiler wrapper of Homebrew
  adds `-w`, so the build shows no warnings, and the program is built
  for the version of macOS that runs (`minos` in `otool -l`).
- **The license.**  `license :cannot_represent`.  The game has the
  Moria/Angband license of `COPYING.eng` (copying and distribution only
  for educational, research and not for profit purposes), with Lua
  5.0.1 (MIT) and tolua built in.  Homebrew accepts only the SPDX
  identifiers of its list and the symbols `:public_domain` and
  `:cannot_represent`, not `LicenseRef-...`; `brew info` shows it as
  `LicenseRef-Homebrew-cannot-represent`.
- **The caveats**, which `brew install` and `brew info` print: the game
  is in Russian, the command is `angband-ru`, the user directory is
  `~/.angband/Angband-ru` (left by `brew uninstall`), and the terminal
  must be UTF-8 or KOI8-R (`LC_ALL=ru_RU.KOI8-R angband-ru`).
- **The test** of the formula (`brew test`) plays the installed
  program in a pseudo-terminal of 80x24 (Ruby's `PTY`), in a UTF-8
  locale, with `-du=` in the test directory and `-n`: the game builds
  its data caches, shows the title screen, Escape goes on to the first
  menu of the character creation and Ctrl-X quits there.  The test
  checks that the game quit with the status 0, that the output has
  the Russian text of the title screen and of the menu in UTF-8, and
  that the user directory has a data cache for each of the 13 files of
  `lib/edit` and the directories `save`, `apex` and `bone`.  It takes
  about ten seconds.
- **Trust.**  Newer versions of Homebrew load the formulae of a tap
  that is not official only when the user trusts them (`brew trust`,
  kept in `~/.homebrew/trust.json`).  `brew install` with the full name
  `USER/NAME/angband-ru` trusts the formula by itself, so give that
  name to the users.
- **Tested** with Homebrew 7.0.21 and GCC 16.2 on macOS 26 on Apple
  silicon only: an Intel Mac and Homebrew on Linux were not tested.  The
  `.pkg` (see "The macOS package") and the formula can both be
  installed on Apple silicon (`/usr/local/bin/angband-ru` and
  `/opt/homebrew/bin/angband-ru`); they share the user directory, and
  the command `angband-ru` runs the one that comes first in `PATH`.

To check a rendered formula without publishing anything, put it into a
local tap with the tarball at a `file://` address:

```
T=$(mktemp -d)
packaging/release/render.sh --url-base "file://$T" --outdir "$T/out"
mkdir "$T/3.0.5r-utf8" && cp dist/angband-ru-3.0.5r-utf8.tar.gz "$T/3.0.5r-utf8/"
brew tap-new --no-git local/angband-ru-test
cp "$T/out/homebrew-tap/Formula/angband-ru.rb" \
    "$(brew --repository local/angband-ru-test)/Formula/"
brew install --build-from-source local/angband-ru-test/angband-ru
brew test local/angband-ru-test/angband-ru
brew audit --strict --new local/angband-ru-test/angband-ru
brew uninstall angband-ru
brew untrust --formula local/angband-ru-test/angband-ru
brew untap local/angband-ru-test
```

Set `HOMEBREW_NO_AUTO_UPDATE=1` and `HOMEBREW_NO_INSTALL_UPGRADE=1` to
keep `brew install` from updating Homebrew and the formula `gcc`.  The
first `brew test` and `brew audit` install the Ruby gems that these
commands need (`minitest`, RuboCop and others) into Homebrew's
`Library/Homebrew/vendor/bundle`, from rubygems.org.  `brew audit`
finds nothing in the formula but the address of the home page, which
it cannot reach while it is the placeholder (`example.invalid`).  The
build takes about 15 seconds.


## The release script

`packaging/release/make-release.sh` makes every file of a release from
one git revision, with the address of the release, the home page and
the maintainer, from the top of the git repository:

```
packaging/release/make-release.sh \
    --url-base https://github.com/USER/angband-ru/releases/download \
    --homepage https://github.com/USER/angband-ru \
    --maintainer 'Your Name <you@example.org>'
```

`PUBLISHING.md` says what to do with the files.  The values are those
of `render.sh` (see "Rendering the recipes"), and without them the
placeholders: files made so are for tests, not for publishing (the
script says so at the start and at the end).  `--rev REV` makes the
release of another revision (`HEAD` by default); changes that are not
committed are not in it.  The script runs these steps, each with the
script of its section, and writes into `dist/` (`--outdir DIR`
elsewhere):

| Step | Script | Files |
|---|---|---|
| `tarball` | `make-tarball.sh --rev` | `angband-ru-3.0.5r-utf8.tar.gz` |
| `render` | `render.sh --tarball` | `release/aur/PKGBUILD`, `.SRCINFO`, `release/homebrew-tap/Formula/angband-ru.rb`, `release/fedora/angband-ru.spec` |
| `pkg` | `build-pkg.sh --rev` | `angband-ru-3.0.5r-utf8-macos-arm64.pkg` |
| `deb-arm64`, `deb-amd64` | `build-deb.sh --arch --rev --maintainer` | `angband-ru_3.0.5r-utf8-1_arm64.deb`, `..._amd64.deb` |
| `rpm-aarch64`, `rpm-x86_64` | `build-rpm.sh --arch --tarball --spec --maintainer` | `angband-ru-3.0.5r_utf8-1.fc44.aarch64.rpm`, `...x86_64.rpm`, and the `.src.rpm` of the native build |
| `sums` | | `SHA256SUMS` |

- **One revision.**  The `.pkg` and the `.deb` are built from the files
  of the revision (`git archive`), the recipes and the `.rpm` from its
  tarball, with the rendered spec file.  The maintainer goes into the
  `.deb` (`Maintainer`, the changelog), the `.rpm` (`Packager`, the
  changelog of the spec file) and the PKGBUILD (`# Maintainer:`); the
  `.pkg` and the formula have no maintainer.  The templates in git keep
  their placeholders.
- **`SHA256SUMS`** lists the tarball and the packages, the files to
  upload to the release, as `sha256sum` and `shasum -a 256` print them
  (`shasum -a 256 -c SHA256SUMS` checks them).  The recipes in
  `release/` are not in it: they are published elsewhere.  The script
  says which files of packages in `dist/` are not of this release (for
  example of an older version): they are not listed, and should be
  deleted.
- **Step by step.**  `--only STEPS` runs only these steps, `--skip
  STEPS` all but these (a list separated by commas; the groups `deb`,
  `rpm` and `packages` name several), `--skip-packages` is `--skip
  packages`: the tarball, the recipes and `SHA256SUMS`, in about half a
  minute.  The step `pkg` runs only on macOS on Apple silicon, the
  others need Docker.  The build of the architecture of the Docker
  machine comes first: the emulated RPM build compares its results of
  `configure` with it.
- **Resumable.**  The script keeps the state in `dist/.release/state`:
  a step is done when it ran for the same inputs (the revision, and the
  values that its files depend on) and its files are still there with
  the same SHA-256.  A step that is done is not run again (`--force`
  runs the chosen steps again), so after a failure (the emulated builds
  fail now and then, see "The Fedora packages") the same command goes
  on with the step that failed, and with another revision or other
  values the steps run again.  A step that runs removes its old files
  first, and `render` and the `rpm` steps need the step `tarball` done
  (the `rpm` steps also `render`).  `--status` shows the state of every
  step for the values given, and does nothing else.  The output of each
  step is also in `dist/.release/logs/STEP.log`, and the logs that the
  build scripts keep (`--keep`) are in `dist/.release/keep/STEP/`.  At
  the end the script lists every step (built now, done before, not
  chosen, failed) and, when all are done, the files to upload.
- **Time.**  On Apple silicon about half an hour: the native packages
  take a minute or less each, the emulated ones (amd64, x86_64) four
  minutes or more, more with the tries again of the RPM build, and the
  `.SRCINFO` is made in an emulated container too.

To check a release, run the tests of the packages on its files, from
the same revision (they compare the packages with the working tree):
`packaging/macos/test-pkg.sh` (and a package of `build-pkg.sh --prefix`,
see "The macOS package"), `packaging/ubuntu/test-deb.sh`,
`packaging/fedora/test-rpm.sh` and `packaging/arch/test-arch.sh` on
`dist/release/aur`.


## Compiler options

The character set options are not in `CFLAGS`.  `configure` puts them
into the make variable `ANGBAND_CHARSET_CFLAGS`, and `src/Makefile.am`
adds that to `AM_CFLAGS`, which make passes to the compiler together
with `CFLAGS`.  So `CFLAGS` can be replaced on the command line, for
example for a debug build, and the options stay:

```
make clean
make CFLAGS="-O0 -g"
```

Only the game in `src/` gets the options.  The sources in `src/lua/`
(the Lua library and `tolua`) are plain ASCII, so the options would
not change a byte there, and they are built without them.


## Text in the C sources

The C sources are UTF-8, but a string or character constant can hold
only characters that KOI8-R has: the Russian letters with ё and Ё, box
drawing, and a few signs such as °, ÷, ≤, ©.  With another character
GCC on Linux stops with the error "converting to execution character
set".  GCC on macOS uses the iconv of the system, which quietly puts
ASCII in place of many such characters (`<<` for «, `No` for №, `-`
for —, `"a` for ä) and stops only at the others.  So check new text
with a build on Linux, for example `tests/linux/run.sh`, or with the
Python check in `ENCODING.md`, "Rules for the C sources".

`tests/compare-asm.sh` checks that the UTF-8 sources compile to the
same program as the KOI8-R sources before the conversion (see
`tests/README.md`).


## Unsupported ports

Only the curses front-end, `src/main-gcu.c`, is supported, on macOS and
Linux.  The rest of the code for other systems is still in the tree,
unchanged, but nobody has converted or tested it:

- the other front-ends, `src/main-*.c` (X11, Xaw, XPJ, GTK, termcap,
  Windows, DOS, Amiga, Macintosh and others), each with a comment that
  says so at its top;
- the hand-written Makefiles `src/Makefile.*` (`Makefile.std`,
  `Makefile.win`, `Makefile.osx` and others).  They do not list
  `z-koi8.c`, so they cannot build the game any more.

These front-ends draw the KOI8-R bytes of the game's text as they are,
and the game tries X11 before curses.  So `configure` no longer looks
for X11, Xaw and XPJ (it used to, whenever it found X11), for GTK
(`--enable-gtk`) or for termcap (when it found no curses), and has no
`--with-x` and `--enable-gtk`; it builds the curses front-end or stops.
Only its old branch for Cygwin still tries to build the Windows
front-end.

Two files of `src/` are not used by the game: `use-obj.c` and
`x-spell.c` are compiled only without `USE_SCRIPT`, which `src/config.h`
defines.  The game takes what happens when an object is used and the
names and descriptions of the spells from the Lua scripts
`lib/script/object.lua` and `lib/script/spell.lua` instead, so
`use-obj.c` and `x-spell.c` are unused copies of them in C, and their
texts are not always the same.  Change the scripts, not these files.


## Tests

The test tools are in `tests/`, and `tests/README.md` describes them.
All the checks at once, from the top of a built tree:

```
tests/run-all.sh
```

It checks the characters of the sources and of the text files, runs
the unit tests, plays scenarios in a pseudo-terminal in UTF-8 and
KOI8-R (the smoke test below among them) and checks the files that the
game writes, then does the same in the Linux container (skipped if
Docker does not run; `--no-linux` skips it), and prints a summary.
`--build` builds the game first, `--quick` leaves out the long
scenarios; see "tests/run-all.sh" in `tests/README.md`.

The check `install` builds the game with `--enable-user-dirs` in a copy
of the tree, installs it into a temporary directory with `make install
DESTDIR=`, makes that read-only and plays the installed program with
`-du=` (see "tests/run-all.sh" in `tests/README.md`).

The parts, from the top of a built tree:

```
tests/unit/run.sh
```

runs the unit tests of the C modules (it builds them by itself).

```
LIB=$(mktemp -d)/lib
tests/ptyrun.py --strict --keys-file tests/birth-keys.txt --timeout 60 \
    --keep-lib "$LIB" --expect 'Сохранение... сделано.' -- -mgcu -n -uTest
tests/compare-raw.sh "$LIB/data"
```

is the smoke test on the host: `tests/ptyrun.py` runs the game in a
pseudo-terminal on a temporary copy of `lib/`, in the locale
`ru_RU.UTF-8` (which the system must have), creates a character with
the keys of `tests/birth-keys.txt`, and keeps the copy in `$LIB`;
`tests/compare-raw.sh` compares the data caches that the game made
with the reference files in `tests/ref-raw/`.  Always run the game
through `tests/ptyrun.py` in tests: started directly in the tree, it
writes into `lib/` and into the real `~/.angband/Angband`.

```
tests/linux/run.sh tests/unit/run.sh smoke
```

builds the game in a Linux container (Docker; on macOS Colima is
enough) and runs the unit tests and the smoke test there.
