# Building Angband 3.0.5r-utf8 (Russian translation)

This is the Russian translation of Angband 3.0.5 (3.0.5r), converted
from KOI8-R to UTF-8.  It is built with `configure` and `make` as a
terminal (curses) program, on macOS and on Linux; nothing else is
supported (see "Unsupported ports").  How the game handles the
character sets is described in `ENCODING.md`.

Contents:

- Requirements
- macOS
- Linux
- A fresh clone and the generated files
- Running the game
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
(The `configure` options `--with-setgid` and `--with-libpath`, which
install the game elsewhere, come from the original game and were not
tested in this version.)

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
