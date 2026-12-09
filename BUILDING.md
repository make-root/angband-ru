# Building Angband 3.0.5r (Russian translation)

The game is built with `configure` and `make` as a terminal (curses)
program, on macOS and on Linux.


## Requirements

- **GCC.**  The game keeps its text in memory in KOI8-R, so the string
  and character constants in the program must be KOI8-R bytes.  The
  game's sources are compiled with `-finput-charset=KOI8-R
  -fexec-charset=KOI8-R`: the first option names the character set of
  the C sources, the second one the character set of the constants in
  the program.  GCC accepts any character set that its iconv knows.
  Clang accepts only UTF-8 there, so it cannot build the game.
  `configure` checks that the compiler accepts these options, and stops
  with an error if it does not.  Tested with GCC 16.2 on macOS and GCC
  14.2 on Debian 13.
- **ncurses** with its headers.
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
(Xcode or the Command Line Tools) is enough.

```
brew install gcc
CC=gcc-16 ./configure
make
```

A plain `./configure` takes clang and stops with an error that says
this.


## Linux

`configure` finds GCC by itself.  On Debian and Ubuntu, install the
compiler and the ncurses headers, then build:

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


## The result

`make` builds the program `src/angband`.  The game looks for its data
in `./lib/`, relative to the current directory, so start it from the
top directory of the tree.
