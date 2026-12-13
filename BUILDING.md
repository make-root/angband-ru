# Building Angband 3.0.5r (Russian translation)

The game is built with `configure` and `make` as a terminal (curses)
program, on macOS and on Linux.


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
  and `get_wch()`.  Without such a library the game is built without
  the curses front-end, and `configure` warns about it.
- **iconv(3).**  The game uses it to find its characters in the
  character set of a terminal whose `wchar_t` is not Unicode (the
  single-byte locales of macOS, such as `ru_RU.KOI8-R`; see
  `src/z-koi8.h`).  It is in the C library of glibc and in the system
  libiconv of macOS; `configure` adds `-liconv` where it is needed, and
  stops with an error if it finds no `iconv_open()`.
- `make` and a POSIX shell.

`configure`, `aclocal.m4`, `src/autoconf.h.in` and the `Makefile.in`
files are generated, and they are kept in the repository.  They were
made by `autoreconf -fi` with Autoconf 2.73 and Automake 1.20.  After
a change to `configure.in`, `acinclude.m4` or a `Makefile.am`, run
`autoreconf -fi` with these versions and commit the generated files
together with the change.


## macOS

On macOS, `cc` and `gcc` are Apple clang.  Install GCC from Homebrew
and give it to `configure` in `CC`.  Homebrew names the program after
the version of GCC: `gcc-16` for GCC 16.  The ncurses of the macOS SDK
(Xcode or the Command Line Tools) is enough: it has the wide-character
functions, which its header declares when `_XOPEN_SOURCE_EXTENDED` is
defined, as `src/main-gcu.c` does.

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
with a build on Linux, for example `tests/linux/run.sh`.

`tests/compare-asm.sh` checks that the UTF-8 sources compile to the
same program as the KOI8-R sources before the conversion (see
`tests/README.md`).


## The result

`make` builds the program `src/angband`.  The game looks for its data
in `./lib/`, relative to the current directory, so start it from the
top directory of the tree.
