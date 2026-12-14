# Test tools

Tools for checking the game while it is converted to UTF-8.  They need
Python 3.9 or newer (standard library only) and bash, and work the same
on macOS and Linux.

| Tool | What it does |
|---|---|
| `tests/ptyrun.py` | runs the game in a pseudo-terminal on a temporary copy of `lib/`, sends keys, looks for expected text |
| `tests/compare-raw.sh` | compares the data caches `lib/data/*.raw` with the reference copies in `tests/ref-raw/`, except the pointers in the file headers |
| `tests/compare-asm.sh` | compares the assembly code of the UTF-8 C sources with that of the KOI8-R sources of a git revision |
| `tests/unit/run.sh` | builds and runs the unit tests of C modules of the game, `tests/unit/test_*.c` |
| `tests/birth-keys.txt` | keys for `ptyrun.py` that create a character, save the game and quit |
| `tests/ref-raw/`, `tests/ref-save/` | reference data from the unmodified game, with two typos of `lib/edit` fixed in task T6.2b (see "Reference data") |
| `tests/linux/run.sh` | builds the game in a Linux container and runs tests there (see "Linux container") |
| `tests/run-all.sh` | runs all the checks below, on the host and in the Linux container, and prints a summary |
| `tests/keys/` | keys and a pref file for the scenarios of `run-all.sh` |

Always run the game through `ptyrun.py`.  Started directly in the working
tree, the game writes into `lib/` (`data/*.raw`, `apex/scores.raw`,
`save/`) and into the real `~/.angband/Angband`.

Build the game before using `ptyrun.py`: it runs `src/angband`.

To run everything at once: `tests/run-all.sh` (see "tests/run-all.sh"
below).


## tests/ptyrun.py

```
tests/ptyrun.py [options] [-- game arguments]
```

### What it does

1. Copies the lib directory (`--lib`, default: `lib/` of this tree) into a
   new temporary directory.
2. Starts the game (`--game`, default: `src/angband`) in a pseudo-terminal
   of 80x24 with `TERM=xterm-256color`.  `LANG` and `LC_ALL` are set to
   `--locale` (default `ru_RU.UTF-8`, a UTF-8 terminal); other `LC_*`
   variables and `LINES`/`COLUMNS` are removed.  In a locale without
   Cyrillic letters, such as C, the game first prints a warning and
   waits for Enter (see "The locale" below).
3. Runs the game in the temporary directory, next to the copy, and sets
   `ANGBAND_PATH` to the copy.  The current directory is what counts:
   every Unix build defines `FIXED_PATHS` (`src/config.h`, because
   `SET_UID` is defined on Unix), so the game ignores `ANGBAND_PATH` and
   uses `DEFAULT_PATH`, which plain `./configure` sets to `./lib/`.
   `ANGBAND_PATH` only helps builds without `FIXED_PATHS`.  So the game
   must be built with the default data path: a build configured with
   `--with-setgid` or `--with-libpath` cannot be tested this way.  The
   exception is the installed game of `configure --enable-user-dirs`
   (task T8.1, see `BUILDING.md`, "Installing the game"): it reads its
   data from the lib folder built into it and writes only into the user
   directory, which `-du=` moves into the copy, with its subdirectories
   `save`, `apex`, `bone` and `data`.  So `--game` names the installed
   program and `--lib` an empty directory, and the copy keeps all that
   the game wrote (the check `install` of `run-all.sh`).
4. Passes `-du=<copy>/user` before the game arguments, so pref files,
   character dumps and spoilers go into the copy, not into the real
   `~/.angband/Angband` (`--no-user-dir` turns this off).  The game finds
   the home directory in the user database (`path_parse()` in
   `src/util.c`), not in `HOME`, so changing `HOME` does not help.
   The game still creates the empty directories `~/.angband/Angband` at
   start-up if they are missing (`create_user_dir()` in `src/main.c` runs
   before the options are read), but writes nothing there.
5. Sends the key steps, then waits until the game exits or `--timeout`
   expires; then the game is killed.  The output is read all the time.
6. Prints a report and deletes the temporary directory.  `--keep-lib DIR`
   saves the copy first.

### Options

| Option | Meaning |
|---|---|
| `--game PATH` | game binary (default: `src/angband` of this tree) |
| `--lib DIR` | lib directory to copy (default: `lib/` of this tree) |
| `--locale NAME` | value for `LANG` and `LC_ALL` (default: `ru_RU.UTF-8`) |
| `--env NAME=VALUE` | set a variable for the game; `--env NAME` unsets it (repeatable) |
| `--encoding ENC` | decode the output with ENC, e.g. `koi8-r` (default: `utf-8`) |
| `--strict` | fail if the output is not valid in ENC (see "Report and exit status") |
| `--keys KEYS` | one step of keys (repeatable) |
| `--keys-file FILE` | steps of keys from a file (repeatable) |
| `--key-encoding ENC` | encoding of non-ASCII characters in keys (default: the `--encoding` value) |
| `--delay SECONDS` | pause before every step, and for `\p` (default: 0.6) |
| `--expect TEXT` | text that must appear (repeatable) |
| `--timeout SECONDS` | kill the game after this time (default: 30) |
| `--raw-out FILE` | save the raw output bytes |
| `--text-out FILE` | save the output without control sequences |
| `--screen-out FILE` | save the screen before every step and at the end |
| `--keep-lib DIR` | copy the temporary `lib/` to DIR after the run (DIR must not exist) |
| `--no-user-dir` | do not pass `-du=` |
| `--show-screen` | print the final screen (it is printed anyway when some text is missing) |

Everything after `--` goes to the game, e.g. `-- -mgcu -n`.  An option
value that starts with `-` is written as `--keys=-`.

### Keys

Keys are sent in steps: each `--keys` is one step, and so is each line of
a `--keys-file`; steps from both options go in command line order.  Before
every step there is a pause of `--delay` seconds.  The pause before the
first step starts only when the game has printed something: the game
throws away input that arrives before it has set up the terminal
(`tcsetattr(..., TCSAFLUSH, ...)` in `src/main-gcu.c`), and on macOS the
first start of a newly built binary can take several seconds.  In a
locale without Cyrillic letters the game prints a warning before it sets
up the terminal and waits for Enter (see "The locale" below): then the
first step is `\r`, and the step after it needs a pause long enough for
the game to set up the terminal (the first step of
`tests/birth-keys.txt` has 3 seconds more).

After Escape the game waits up to 0.45 s for the rest of a possible
keypad sequence (`inkey_aux()` in `src/util.c`; the sequences are macros
from `lib/pref/pref-gcu.prf`).  Keys that come sooner are not lost, but
the screen changes later than expected.  That is why the default
`--delay` is 0.6 s.  Slow actions need a longer pause, e.g. `\p{2}`.

The syntax is the game's own macro syntax (`text_to_ascii()` in
`src/util.c`) plus pauses:

| Write | Sends |
|---|---|
| `\e` | Escape |
| `\r` | Enter (carriage return) |
| `\n` `\t` `\b` `\a` | line feed, tab, backspace, bell |
| `\s` | space |
| `\\` `\^` | backslash, caret |
| `\xNN` | the byte NN (two hex digits), e.g. `\xE1` |
| `^X` | Ctrl-X, e.g. `^x` = byte 0x18 |
| `\p` | (nothing) a pause of `--delay` seconds |
| `\p{SECONDS}` | (nothing) a pause of SECONDS, e.g. `\p{2.5}` |
| any other character | the character, encoded with `--key-encoding` |

Any other escape is an error.  So Cyrillic can be sent as text (`--keys
'Тест'`, encoded as UTF-8 or as KOI8-R by `--key-encoding`) or as bytes
(`--keys '\xF4\xC5\xD3\xD4'`, "Тест" in KOI8-R).

From task T4.3 on, the game reads the keys as characters of its locale
(`get_wch()` in `Term_xtra_gcu_event()`, `src/main-gcu.c`) and takes
each as the KOI8-R byte that it shows as that character.  So Russian
text must be typed in the character set of the terminal, as a real
keyboard would: leave `--key-encoding` at its default, the `--encoding`
that matches `--locale`.  For example, a name typed at the prompt of
the character creation (step 13 of `tests/birth-keys.txt`):

- UTF-8 terminal (the default): `--keys 'Арагорн\r'`;
- KOI8-R terminal: `--locale ru_RU.KOI8-R --encoding koi8-r --keys
  'Арагорн\r'` (the same as `--keys '\xE1\xD2\xC1\xC7\xCF\xD2\xCE\r'`);
- CP1251 on macOS: `--locale ru_RU.CP1251 --encoding cp1251 --keys
  'Арагорн\r'`.

A character that KOI8-R does not have (`€` in a UTF-8 terminal) is
ignored, and so is a Russian letter in a locale without them, such as C.
Escape, Enter, Ctrl keys and the escape sequences of the arrow keys
(`\e[A`, ASCII) come as before.  Bytes that are not a character of the
terminal (`\xC1` in a UTF-8 terminal: a KOI8-R key sent with the wrong
`--key-encoding`) are dropped too, but on macOS curses drops with them
the keys that follow in the same step (up to about 50 bytes), so put
such a byte in a step of its own.  Before task T4.3 the game took every
byte as a KOI8-R key, whatever the locale: a Russian letter in UTF-8
became two wrong characters.  Before task T4.3a the game on Linux made
the byte 0xFF (`Ъ` in KOI8-R) the quit character of the terminal
(`keymap_game_prepare()` in `src/main-gcu.c` wrote `(char)-1` for
"disabled", which is right on macOS, but on Linux the value is 0), so
that letter sent SIGQUIT; now the value comes from `_POSIX_VDISABLE`.

The game sets three control keys of the terminal itself
(`keymap_game_prepare()`): Ctrl-C (`^c`) is the interrupt character,
Ctrl-Z (`^z`) the suspend character, and the quit character is off.

- Ctrl-C sends SIGINT (`handle_signal_simple()` in `src/files.c`).
  Before there is a character (e.g. in the menus of the character
  creation) the game quits at once.  In the game the first one does
  nothing visible, the next ones beep, the fourth in a row prints
  `Будет совершено самоубийство!`, and the fifth kills the character
  ("прерыванием") and shows the tombstone.  Any other key starts the
  count again.
- Ctrl-Z sends SIGTSTP: the game leaves curses and stops itself with
  SIGSTOP (`handle_signal_suspend()`).  `ptyrun.py` cannot continue
  it, so the run ends with the timeout.
- Ctrl-\ (`\x1C`) is an ordinary key: `Нажмите '?' для справки.`.

A keys file is UTF-8 text with one step per line.  Blank lines and lines
whose first non-blank character is `#` are skipped.  Whitespace at both
ends of a line is ignored: write `\s` for a space there.  A `#` key at the
start of a line is written `\x23`.

```
# Splash screen: any key.
\s
# Ctrl-X: save and quit.
^x
```

### Expected text

The output is decoded with `--encoding`; bytes that are not valid there
become U+FFFD.  An expected text counts as found
if it appears

- on one line of the screen at any moment, or
- anywhere in the text output (see `--text-out` below).

Matching is exact and case-sensitive.  The screen is rebuilt by a small
xterm emulator inside `ptyrun.py`.  The raw output is not enough: curses
redraws only the cells that changed and puts colour codes between words,
so a phrase seldom comes as one piece.

### Output files

- `--raw-out`: the bytes as the game wrote them.
- `--text-out`: the decoded output without control sequences, in UTF-8.
  Wherever the cursor jumps there is a line break, so pieces from
  different places of the screen are not glued together.
- `--screen-out`: the screen before every step (headed by the step, e.g.
  `before step 2, tests/keys.txt:5: \s (1.73 s)`, or `(screen unchanged)`)
  and the final screen.  The emulator ignores the switch to the alternate
  screen, so the final screen is the last screen of the game, with what
  the game printed on exit (e.g. the error from `quit()`) below it.
- `--keep-lib DIR`: the lib copy after the run, with `data/*.raw`,
  `apex/scores.raw`, `save/` and `user/`.

### Report and exit status

The report on stdout gives the command, how the game ended (exit status,
signal or timeout), the key steps that were not sent because the game had
exited, and `found` or `MISSING` for every expected text.  If the output
is not valid in `--encoding` (bytes that are not UTF-8, in a UTF-8
terminal), the report says so with the first bad byte: as a note, or,
with `--strict`, as a failure (status 1).

| Status | Meaning |
|---|---|
| 0 | every expected text was found (also when none was given) |
| 1 | some expected text was not found, or the output was not valid in `--encoding` with `--strict` |
| 2 | usage error, or the run itself failed |

A timeout is not a failure by itself: a run without keys that quit the
game simply ends with the timeout.  Give such runs a short `--timeout`.

### The locale

From task T2.4 on, the game takes its locale from the environment
(`setlocale(LC_CTYPE, "")` in `src/main.c`), so `--locale` sets the
character set of its terminal.  Before it sets up the screen, the game
checks that this character set has the Russian letters
(`koi8_locale_has_cyrillic()` in `src/z-koi8.c`): UTF-8, KOI8-R and the
other Cyrillic character sets have them, the C and POSIX locales do not.
If it has not, the game prints a warning in English, waits for Enter
and goes on:

```
Warning: the character set of the locale has no Cyrillic letters, so the
terminal cannot show the Russian text of the game.
  Locale "C", character set "US-ASCII".
Start the game in a UTF-8 locale, for example:  LC_ALL=ru_RU.UTF-8 angband
Press Enter to continue anyway.
```

With glibc the character set of the C locale is `ANSI_X3.4-1968`.  If
the system does not have the locale that the environment names, the
third line becomes two that say so: `The locale "en_US.UTF-8" from LANG
is not available on this system, / so the locale is "C", ...`.

So a run in the C locale sends Enter first.  The Russian text is `?`
there, and the walls of the town are `#` (see below):

```
tests/ptyrun.py --locale C --keys '\r' \
    --keys-file tests/birth-keys.txt --timeout 60 \
    --expect 'has no Cyrillic letters' --expect '#####' -- -mgcu -n -uTest
```

The game keeps its text in KOI8-R, one byte for each character and
cell.  From task T4.2 on, the curses front-end (`Term_text_gcu()` in
`src/main-gcu.c`) shows every byte as a wide character of the locale
(the table of `koi8_locale_wchars()` in `src/z-koi8.c`), and curses
writes it in the character set of the terminal.  So the Russian text is
read with the encoding of the terminal:

- UTF-8 (the default of `--locale` and `--encoding`): every character
  as itself, the walls of the town (`lib/pref/font-gcu.prf`) as `▒`
  (U+2592) and `░`.  `--strict` checks that all the output is UTF-8.
- KOI8-R (`--locale ru_RU.KOI8-R --encoding koi8-r`): in glibc every
  character as its KOI8-R byte, the walls as 0x91 and 0x90.  The
  KOI8-R locale of macOS takes the box drawing characters, blocks and
  signs (0x80-0xBF but for ё and Ё) for control characters, and its
  `wchar_t` is not Unicode.  There the letters come as their KOI8-R
  bytes, and those characters as similar ASCII characters: `#` for the
  walls and other blocks, `-` `|` `=` `+` for the lines and corners of
  the frames (`koi8_to_ascii()` in `src/z-koi8.h` lists them all).
  Every character still takes one cell, so the map keeps its layout.
- The other single-byte Cyrillic locales of macOS, such as
  `ru_RU.CP1251` (`--encoding cp1251`) and `ru_RU.ISO8859-5`
  (`--encoding iso8859_5`): the same, with the letters in their
  character set.
- A locale without Cyrillic letters, such as C: after the warning,
  ASCII as itself, the letters as `?`, the walls as `#`.

Before task T4.2 the game wrote the KOI8-R bytes whatever the locale
(through the narrow `waddch()`), and its Russian text could be read
only in a KOI8-R terminal; the old builds used under "Reference data"
below still do.  In the KOI8-R locale of macOS curses then wrote the
walls, the byte 0x91, as `~Q` in two cells (see "The savefile"), in
the C locale it wrote the bytes 0x80-0x9F as `~@` to `~_` on both
systems, and in a UTF-8 locale the Russian text was lost: curses on
macOS dropped the bytes 0x80-0xFF, and on Linux wrote the letters in
the `M-` notation (`M-A`, three cells, for 0xC1).

### Examples

The known start-up failure of the unmodified game on macOS (commit
`094e877`, built in `$REF` as under "Making the reference data again",
but without the change of the locale name): macOS has no locale named
`ru_RU.koi8r`, which `src/main.c` asks for, so the game stays in the C
locale, where `<ctype.h>` takes no byte above 0x7F for printable, and
`my_fgets()` drops the Russian names in `terrain.txt`.  Two Escapes
close the two `-далее-` prompts, then the game exits with status 1:

```
tests/ptyrun.py --game "$REF/src/angband" --lib "$REF/lib" \
    --encoding koi8-r --expect terrain.txt --keys '\e' --keys '\e' -- -mgcu
```

From task T2.2 on, the game takes the character classes and case from
its own KOI8-R tables (`a_isprint()` and the others in `src/z-util.c`),
not from the locale, so it reads its data in any locale.

Keep the lib copy and compare the data caches with the reference
(`compare-raw.sh` skips the pointers in the file headers, see "Pointers
in the .raw headers" below):

```
tests/ptyrun.py --timeout 10 --keep-lib /tmp/run1 -- -mgcu
tests/compare-raw.sh /tmp/run1/data
```

With `--locale C` the game would wait for Enter at its warning until
the timeout and write no data caches (see "The locale" above).

Terminal settings: a UTF-8 terminal is the default (`--locale
ru_RU.UTF-8 --encoding utf-8`), a KOI8-R terminal is `--locale
ru_RU.KOI8-R --encoding koi8-r`.

A new character in a UTF-8 terminal, with the output checked to be
UTF-8 and the walls of the town drawn as `▒`:

```
tests/ptyrun.py --strict --keys-file tests/birth-keys.txt --timeout 60 \
    --expect 'Провалы Ангбэнда' --expect '▒▒▒▒▒' \
    --expect 'Сохранение... сделано.' -- -mgcu -n -uTest
```

Debugging a key sequence: `--screen-out FILE` shows what the game showed
before every step.


## tests/compare-raw.sh

```
tests/compare-raw.sh DIR [REFDIR]
```

Compares the `.raw` files in DIR byte by byte with the reference
directory REFDIR (default: `tests/ref-raw/`), except bytes 40-71 of every
file: they are pointers that change from run to run (see "Pointers in
the .raw headers" below).  Bytes are counted from 0.  Every reference
file must have a copy in DIR with the same length and the same bytes
0-39 and from 72 to the end, and DIR must have no other `.raw` files.
Files without the `.raw` extension in REFDIR (such as `SHA256SUMS`) are
not used.  Fresh files from the game are compared as they are, without
any preparation.

Before the comparison, both files of a pair must have the 72-byte header
of a 64-bit little-endian system: at least 72 bytes, and `head_size`
(bytes 8-15, little-endian) equal to 72.  Otherwise bytes 40-71 are not
the pointers (on a 32-bit or big-endian system the header is laid out
differently), and the file is `BADHEADER`.

The script prints a status for every file and a summary:

| Status | Meaning |
|---|---|
| `same` | same length, same bytes except bytes 40-71 |
| `DIFFERENT` | another length, or another byte outside 40-71; the first such byte is shown |
| `BADHEADER` | the file in DIR or the reference file (named in the reason) has no 72-byte header |
| `MISSING` | the reference file has no copy in DIR |
| `EXTRA` | a `.raw` file in DIR has no reference file |
| `ERROR` | a file could not be read |

| Exit status | Meaning |
|---|---|
| 0 | every file is `same` |
| 1 | some file is not `same`, or is extra |
| 2 | usage error, DIR does not exist, there is no reference data, or `python3` is not found |

The bytes are compared by `python3`, not by `cmp`: the `cmp` options
that skip bytes are not the same in BSD and GNU `cmp`.


## tests/compare-asm.sh

```
tests/compare-asm.sh REVISION
```

Checks the conversion of the C sources from KOI8-R to UTF-8 (task
T1.2).  The game keeps its text in KOI8-R, and the UTF-8 sources are
compiled with `-finput-charset=UTF-8 -fexec-charset=KOI8-R` (see
`BUILDING.md`), so every string and character constant must come out
as the same bytes as from the KOI8-R sources.  The script compiles
every C file that make compiles to assembly code (`-S -g0`), once from
the working tree and once from REVISION, a commit with the KOI8-R
sources, and compares the two.  `3ed5ef4` is the last such commit.

1. It copies the files that git knows from the working tree to a
   temporary directory, the same way as `tests/linux/run.sh`, and runs
   `./configure` there.  The Lua bindings `src/l-*.c` are not in git:
   make builds `src/lua/` and generates them with its `tolua`, as in a
   real build.
2. It unpacks `src/` of REVISION with `git archive`, adds
   `src/autoconf.h` of the configured copy, and generates the
   `src/l-*.c` of REVISION from its `src/l-*.pkg` with the same `tolua`
   and the same commands.
3. The files are `angband_SOURCES` (with `ANGBAND_OBJS`, the objects
   that configure may add) of `src/Makefile.am`, and `liblua_a_SOURCES`
   and `tolua_SOURCES` of `src/lua/Makefile.am`: 57 and 32 files.  The
   command is `COMPILE` of the Makefile in that directory, so `-D`, `-I`
   and `CFLAGS` are the same for both trees:
   - working tree: as make runs it, with the character set options from
     configure (`ANGBAND_CHARSET_CFLAGS`) in `src/` and none in
     `src/lua/`;
   - REVISION: without `ANGBAND_CHARSET_CFLAGS`, followed by
     `-finput-charset=KOI8-R -fexec-charset=KOI8-R`.
4. The `.file` and `.ident` lines (file name, compiler version) are not
   compared.

Everything happens in a temporary directory (in `$TMPDIR`, default
`/tmp`), which is removed at the end; the tree is not changed.  `CC`
names the compiler, `gcc-16` by default; on Linux `CC=gcc`.  A run
takes about 50 seconds on macOS and 25 in the container.

| Status | Meaning |
|---|---|
| `same` | the same assembly code |
| `DIFFERENT` | other assembly code; the start of the diff follows |
| `MISSING` | the file is not in REVISION |
| `ERROR` | the file could not be compiled or generated |

| Exit status | Meaning |
|---|---|
| 0 | every file has the same assembly code |
| 1 | some file has not |
| 2 | usage error, unknown revision, no compiler, or the copy, configure or the build of `src/lua/` failed |

Comments and code that is not compiled do not reach the assembly code.
The Russian text of `main-win.c` and of the `WINDOWS` branches in
`z-util.c` (removed in task T2.2) is under `#ifdef WINDOWS`, that of
`use-obj.c` and `x-spell.c` under `#ifndef USE_SCRIPT` (this build
defines `USE_SCRIPT`), and that of `main-gcu.c` is a comment.  For such
text the check is that the conversion is lossless:
`iconv -f UTF-8 -t KOI8-R` of every converted file gives the bytes of
REVISION.

In the Linux container the build directory `/build` has no `.git`, so
run the script of the mounted repository, `/src/tests/compare-asm.sh`;
it only reads the tree.  git refuses `/src`, which belongs to another
user, unless it is marked safe; the `GIT_CONFIG_*` variables do that
for this command only:

```
tests/linux/run.sh 'GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.directory \
    GIT_CONFIG_VALUE_0=/src CC=gcc /src/tests/compare-asm.sh 3ed5ef4'
```


## tests/unit/run.sh

```
tests/unit/run.sh
```

Builds and runs the unit tests.  A unit test is a C program,
`tests/unit/test_NAME.c`, built together with the files of `src/` that
it tests: the list `TESTS` at the top of the script names them.  There
is no need to configure or build the game first.

| Program | What it tests |
|---|---|
| `test_koi8` | `src/z-koi8.c`: the KOI8-R table against `iconv(3)`; all 256 bytes through UTF-8 and back; `ucs_to_koi8()` of every code point; the replacements of characters that KOI8-R does not have; the case of the 33 Russian letters; the classes and the case of all 256 bytes; `koi8_letter_index()`; every valid UTF-8 character; bad UTF-8; results cut to the size of the buffer; conversion in place |
| `test_util` | `src/z-util.c` (built with `src/z-koi8.c`): `a_isalpha()`, `a_isupper()`, `a_islower()`, `a_isprint()`, `a_toupper()` and `a_tolower()` give what the `koi8_*` functions give, for every byte, also as a signed char; `a_isspace()` is true for the six ASCII white space characters only, `a_iscntrl()` for 0x00-0x1F and 0x7F only; ASCII as `<ctype.h>` in the C locale; `my_stricmp()` and `my_strnicmp()` of Russian letters; the same answers in other locales; `plog()` writes `argv0: message` to stderr in the character set of the locale (`?` for the letters in C, UTF-8, KOI8-R), and only calls `plog_aux` when that is set |
| `test_locale` | `src/z-koi8.c`: `koi8_codeset_has_cyrillic()` of the names of character sets that macOS and glibc give, of other spellings and of names that are not in its list; `koi8_locale_has_cyrillic()` in the locales of this system: false in C and POSIX, true in the UTF-8 and Cyrillic locales, false in the others |
| `test_line` | `src/z-koi8.c`: `koi8_line_from_utf8()`, which makes every line that `my_fgets()` reads from a text file (UTF-8) into KOI8-R: the byte order mark; tabs, with the tab stops counted in characters, not in bytes of UTF-8; control characters dropped; replaced characters and bad UTF-8; the limit of the length; KOI8-R lines, converted to UTF-8, give what the old `my_fgets()` gave for them |
| `test_text` | `src/z-koi8.c`: `text_fprintf()`, `text_vfprintf()`, `text_fputs()` and `text_fputc()`, which write in UTF-8 the text files that the game reads back with `my_fgets()`: every byte, the Russian letters, ё and Ё, box drawing; ASCII as `fprintf()` writes it; widths and precisions count characters, not bytes of UTF-8; results longer than the buffer of the function (up to 100000 characters) written whole; the lines read back through `koi8_line_from_utf8()`; write errors and failed conversions reported as by `fprintf()` |
| `test_wchar` | `src/z-koi8.c`: the characters of the terminal.  `koi8_to_ascii()` of all 256 bytes (the ASCII replacements, by the kind of each box drawing character, block and sign); `koi8_from_locale_wchar()` with a table made by the test; in the locales of this system, `koi8_locale_wchar_is_unicode()` and the table of `koi8_locale_wchars()`: every byte 0x80-0xFF is either its own character (printable, one cell, the code point where `wchar_t` is Unicode, bytes that iconv turns back into the same KOI8-R character, and for KOI8-R, CP1251 and ISO-8859-5 the right byte of every Russian letter) or its ASCII replacement; no letter is replaced in a Cyrillic locale; the number of replacements; the keyboard direction, `koi8_from_locale_wchar()`, gives every byte back; `koi8_locale_fputs()` (the messages on stderr) before `setlocale()` and in each locale: ASCII as it is, every other byte as the bytes of its wide character or its ASCII replacement, the letters as UTF-8, KOI8-R, CP1251 or `?`, a whole message against bytes written out, `EOF` on a stream open for reading only; `koi8_from_locale()` (the `-u<name>` argument) before `setlocale()` and in each locale: the way back of `koi8_locale_fputs()` for every byte, a message, a name with io and IO, ASCII as it is, in the UTF-8 locales the characters that KOI8-R lacks and bytes that are not UTF-8, no letters in a locale without them, a result cut short at every size |

- The programs are compiled the way make compiles the game in `src/`:
  with GCC and `-finput-charset=UTF-8 -fexec-charset=KOI8-R` (see
  `BUILDING.md`).  The script first checks, as `configure` does, that
  with these options the UTF-8 letter U+0430 becomes the KOI8-R byte
  0xC1.
- `CC` names the compiler: `gcc-16` by default if there is one (GCC
  from Homebrew on macOS), otherwise `gcc`, so on Linux nothing needs to
  be set.  `CFLAGS` are `-O2 -g -Wall -Wextra` by default.
- `test_koi8` compares with `iconv(3)`, and `src/z-koi8.c` uses it
  (`koi8_locale_wchars()`).  It is in the C library on Linux (glibc) and
  in libiconv on macOS; the script finds out whether the programs need
  `-liconv`.
- `test_util` runs its tests again in each of the locales `C`,
  `ru_RU.UTF-8`, `ru_RU.KOI8-R` and `ru_RU.koi8r` that the system has,
  and the `a_*` functions must give the same answers in all of them.  A
  locale that the system does not have is skipped, with a line that
  says so: macOS has no `ru_RU.koi8r`, while glibc knows its KOI8-R
  locale under both names.  For each locale the test also prints for
  how many of the 256 bytes `<ctype.h>` gives other answers, which shows
  that the locale was really changed: 128 in the C locale, 62 in the
  KOI8-R locale of macOS (most of 0x80-0xBF is not printable there), 0
  in that of glibc.
- `test_locale` sets each locale of its list that the system has
  (`LC_CTYPE`), skips the others with a line that says so, and prints
  for each `nl_langinfo(CODESET)` and the bytes that `wctomb()` gives
  for U+0430 (the small letter a).  These show why the game needs both
  (see `src/z-koi8.h`): on macOS `wctomb()` fails for U+0430 in the
  single-byte Cyrillic locales (`ru_RU.KOI8-R`, `ru_RU.CP1251`,
  `ru_RU.ISO8859-5` ...), where only the name of the character set
  tells, and in `ru_RU` or `en_US` the name is empty, where only
  `wctomb()` tells; in `ja_JP.SJIS`, `zh_CN.GBK` and `zh_TW.Big5` it
  writes other bytes instead of failing.  The macOS locales of the list
  are 21 of 22 (not `ru_RU.koi8r`), those of the Linux container 6 of
  18.
- `test_line` holds a copy of the loop of `my_fgets()` as it was before
  task T3.1, when the text files were KOI8-R.  It converts KOI8-R lines
  to UTF-8 (every line of one and two bytes, and random lines of up to
  about 1100 bytes) and checks that `koi8_line_from_utf8()` gives for
  them what that loop gives for the KOI8-R lines, with buffers of many
  sizes.
- `test_text` writes its files in the current directory (the temporary
  directory of the script), reads them back and compares them byte by
  byte with the UTF-8 that it expects.  The functions must fail, as
  `fprintf()` does, on a stream open for reading only, and
  `text_fprintf()` must fail and write nothing when the C library cannot
  make the text (`%ls` of U+0430 in the C locale).  A C library that
  makes it anyway would skip that check, with a line that says so; the
  C libraries of macOS and glibc fail.
- `test_wchar` sets each locale of its list that the system has, skips
  the others with a line that says so, and prints for each
  `nl_langinfo(CODESET)`, whether `wchar_t` is Unicode, how many of the
  bytes 0x80-0xFF are replaced, and the wide characters of 0x91 (the
  medium shade of the walls) and 0xC1 (the small letter a).  On macOS:
  the UTF-8 locales replace none; `ru_RU.KOI8-R`, `ru_RU.CP1251`,
  `ru_RU.ISO8859-5`, `ru_RU.CP866` and `uk_UA.KOI8-U` have no Unicode
  `wchar_t` and replace 62 (the box drawing characters, blocks and
  signs, which these locales take for control characters, but none of
  the letters); C, POSIX, `en_US.ISO8859-1` and `en_US.US-ASCII` replace
  all 128.  In glibc `wchar_t` is always Unicode, and the KOI8-R locale
  replaces none.  12 of the 13 locales of the list are on macOS (not
  `ru_RU.koi8r`), 6 in the Linux container.
- Everything is built in a temporary directory (in `$TMPDIR`, default
  `/tmp`), which is removed at the end; the tree is not changed.
- A test program prints `ok` or `FAILED` for every test function, with
  the number of checks, and every failed check (the first 20 of each
  test function) with its line in the source of the test.  A run takes
  a few seconds.

| Exit status | Meaning |
|---|---|
| 0 | every test program passed |
| 1 | some test program failed |
| 2 | usage error; the compiler is not found or does not take the character set options; a test program could not be built |

In the Linux container: `tests/linux/run.sh tests/unit/run.sh` (add
`smoke` for the smoke test too).

### Text in the tests

The tests are compiled with `-fexec-charset=KOI8-R`, so a character in
a string or character constant becomes KOI8-R bytes, and GCC on macOS
quietly puts ASCII in place of a character that KOI8-R does not have
(`<<` for «, see `BUILDING.md`).  A test of such characters would then
test the wrong input.  So write the bytes above 0x7F of test data as
`\x` escapes: the compiler takes an escape as the byte it names,
whatever `-fexec-charset` says.  The test sources are plain ASCII, so
they compile to the same code with and without the character set
options.
A `\x` escape takes all the hex digits that follow it, so end the
literal after the escape when a hex digit comes next: `"\xD0\x96" "A"`.

### iconv on macOS

The iconv of macOS does not fail on a character that the target
character set does not have.  It puts a similar character in its place
and reports the conversion as reversible: U+00A1 becomes `!` in KOI8-R,
U+2014 becomes `-`, « becomes `<<`, and `iconv()` returns 0.  (This is
the iconv that GCC uses for `-fexec-charset`.)  So `test_koi8` asks
iconv only about the 256 characters that KOI8-R has, in both
directions.  For all other code points it checks that `ucs_to_koi8()`
gives -1: KOI8-R has a character only if it is in the table, and the
table is checked against iconv.  Found in task T2.1.


## tests/run-all.sh

```
tests/run-all.sh [--build] [--quick] [--no-linux] [--asm] [--only LIST]
                 [--keep DIR]
```

Runs all the checks below, one after the other, and prints a summary:
`ok`, `FAIL` or `skipped` (with the reason) and the time of each check.
The game must be built in the tree first (`CC=gcc-16 ./configure &&
make` on macOS, `./configure && make` on Linux, see `BUILDING.md`), or
give `--build`, which runs `./configure` (on macOS with `CC=gcc-16`,
unless `CC` is set) if the tree is not configured, and then `make`.

| Check | What it checks |
|---|---|
| `source-chars` | `src/*.c` and `src/*.h` are UTF-8 and have only characters of KOI8-R (the Python check of `ENCODING.md`) |
| `roundtrip` | the text files of `lib/` (all but the fonts and the directories that the game writes: `apex`, `bone`, `data`, `save`, `user`) and `readme.txt`, `history.txt`: UTF-8 -> KOI8-R -> UTF-8 gives the same bytes, so the game reads them without loss; the English documents (`*.eng`, `*.md`, `tests/README.md`) are UTF-8 |
| `recode-history` | the commits that converted files to UTF-8 (`4d067c3` the C sources, `0d1ff21` the documents, `07e9227` and `36f8baf` `lib/`) changed only the character set: the old file (KOI8-R, or Latin-1 for `THANKS.eng` and `changes.eng`) converted to UTF-8 is the new one, and back (item 2 of the checks of the plan); skipped without the git history |
| `unit` | `tests/unit/run.sh` |
| `birth` | `tests/birth-keys.txt` (`-mgcu -n -uTest`) in a UTF-8 terminal with `--strict` and in a KOI8-R terminal: the splash screen (`Провалы Ангбэнда`, `3.0.5r-utf8`), the walls of the town, `Сохранение... сделано.` |
| `raw` | `tests/compare-raw.sh` on the data caches of both runs of `birth` |
| `savefile` | `tests/ref-save/501.Test` loads in both terminals (the keys of "The savefile"): the name prompt, `Имя    Test`, `Класс  Маг`, the walls |
| `graphics` | `-g` and the name `Пётр Ёжиков` typed in (`tests/keys/birth-yo.keys`), in both terminals: the name, the walls `▒` (line drawing characters of the terminal) |
| `output-files` | on the reference savefile, `tests/keys/output-files.keys` with `tests/keys/output-files.prf` as `lib/user/Test.prf`: the character dump `Test.txt` (with the description of an artifact), the HTML screenshot `dump.html` (`charset=utf-8`), the eight dumps of settings into `Test.prf` (every block once, the lines of the player kept, the keymap of `ш` works) and the four spoiler files: all UTF-8 with Russian text, and byte for byte the same in both terminals |
| `filenames` | `-uАрагорн` (in the character set of the terminal) and the file names `дамп.txt` and `снимок.html` typed in (`tests/keys/birth-aragorn.keys`): `lib/save/<uid>.Арагорн` and the files have UTF-8 names and contents; then the savefile loads with `lib/user/Арагорн.prf`, whose keymap works and whose last line is an error: `Не удалось понять 'Z:плохая строка'`, and loaded again with `=` `L`, `Не удалось загрузить 'Арагорн.prf'!` (`tests/keys/load-aragorn.keys`) |
| `layout` | the keymaps of the Russian keyboard layout (task T7.1): first, without the game, `lib/pref/keys-ru.prf` maps every Russian letter in both keysets to what the Latin key of its place does there (its keymap in `lib/pref/pref.prf`, or the key itself), and `pref-gcu.prf` includes it; then, on the reference savefile, `tests/keys/layout.keys` in both terminals: Russian letters as commands of the original and of the roguelike keyset (`ш` the inventory, `я` a rod or a wand), `н` and `Н` as "yes" in `get_check()`, in the option menu and in the monster recall, the Latin keys as before, an inscription with Russian letters.  The screen after each step is checked with the lines `#=` and `#!` of the keys file (see "tests/keys/") |
| `install` | the installed game (task T8.1): in a copy of the tree (the files that git knows), `./configure --enable-user-dirs --prefix=<work>/inst`, `make -j4` and `make install DESTDIR=<work>/stage`, then the files are moved to the prefix.  It checks that `make install` wrote nothing outside `DESTDIR`, and installed `bin/angband-ru` (with the path of the lib folder in it) and the files of `lib/edit`, `file`, `help`, `info`, `pref` and `script` but `delete.me`, the same bytes as in the tree, readable by all, nothing setuid or setgid, and nothing else.  Then the prefix is made read-only (`chmod -R a-w`), and the installed program runs with `--lib` an empty directory, so `-du=` is the only place to write, in both terminals: `tests/birth-keys.txt` (the copy has only `user/`, with `save/<uid>.Test`, `apex/scores.raw` and the 13 data caches in `data/`, which `compare-raw.sh` compares with the reference); the savefile loads (`Имя    Test`), `Q` `y` `@` kills the character, and the high scores show `Test, Человек-Маг, уровень 1`, `Убит самоубийством в городе` (`scores.raw` is no longer empty); the data caches were not made again.  Then an update: `lib/edit/limits.txt` is replaced by a copy with its old modification time (`cp -p`), and the game makes `limits.raw` again, and only that.  The files of the prefix (mode, size, modification and status change time) do not change but for the update, and the game does not create `~/.angband/Angband-ru` |
| `stderr` | the game on an empty `lib/` quits with `Не удалось открыть файл './lib/file/news.txt'` in the character set of the locale: UTF-8 (`--strict`), KOI8-R, and `?` for the letters in the C locale (`--encoding ascii --strict`) |
| `asm` | only with `--asm`: `tests/compare-asm.sh` of commit `4d067c3` against `3ed5ef4`, in a clone in the work directory (see below) |
| `linux` | `tests/linux/run.sh` with the command `tests/run-all.sh --no-linux` (and `--quick`, `--only` as given): the build and all the checks above in the container; its summary is shown under this line |

- Every game runs through `tests/ptyrun.py`, on a copy of `lib/` and with
  `-du=` there, and all files go into a work directory: a temporary one
  in `$TMPDIR` (default `/tmp`), removed at the end, or `--keep DIR`
  (DIR must not exist), which keeps the logs (`<check>.log`), the
  reports and screens of the games and the lib copies (`<check>/`).
  `TMPDIR` is set to the work directory for the tools (`ptyrun.py`, the
  unit tests, `compare-asm.sh`), and the game runs only on the copies,
  so the tree and the real `~/.angband/Angband` stay as they were.
- The checks in a pseudo-terminal run the game in a UTF-8 and in a
  KOI8-R terminal at the same time (two games, which mostly wait for
  keys).  In the KOI8-R locale of macOS the walls are `#` (see "The
  locale"), elsewhere `▒`.  The checks are skipped if the system has no
  locale `ru_RU.UTF-8` or `ru_RU.KOI8-R`.
- `linux` is skipped, with the reason, if `docker` is not found, if
  Docker does not run (on macOS: `colima start`), or if the container
  cannot see the repository: Colima shares only the home directory, so
  a clone in `/tmp` runs everything but this check.  `--no-linux` skips
  it too.
- The assembly code: `tests/compare-asm.sh` compares the working tree
  with a revision, and since task T2.1 the tree has more and other
  sources than the KOI8-R commit `3ed5ef4`, so the check makes sense
  only for commit `4d067c3` of task T1.2.  `--asm` makes a clone of the
  repository in the work directory, puts the files of `4d067c3` there
  with `git archive` (all with the time of the commit, so make does not
  remake the autotools files) and runs the `tests/compare-asm.sh` of that
  commit against `3ed5ef4`.  Its result cannot change with later
  commits, so it is not run by default.
- `--quick` leaves out `graphics`, `output-files`, `filenames`, `layout`
  and `install` (here and in the container).  `--only LIST` runs only the named checks
  (`raw` needs `birth`).
- If a check fails, the end of its log is printed at once.
- `install` copies the files of the tree that `git ls-files` lists.  In
  the container the build directory has no `.git`; there it takes the
  list of the files that `tests/linux/run.sh` copied, which run.sh gives
  to the commands in `ANGBAND_TREE_FILES`.  Without either the check is
  skipped.  On macOS it builds with `CC=gcc-16` unless `CC` is set.  In
  the container the games run as root, for whom the read-only prefix is
  writable; there only the comparison of the files of the prefix
  catches a write.

| Exit status | Meaning |
|---|---|
| 0 | every check is `ok` or `skipped` |
| 1 | some check failed |
| 2 | usage error, the game is not built (without `--build`), or the run was interrupted |

A full run takes about 10 minutes on macOS (Apple silicon): 5 on the
host (the longest checks are `output-files`, 70 s, `filenames`, 60 s,
and `layout` and `install`, 50 s each) and 5 in the container (with the
build there); `--no-linux` about 5 minutes, `--quick` 1.5 minutes with
the container and 40 seconds without.

### tests/keys/

The keys of the scenarios, in the format of `ptyrun.py` (see "Keys"),
each with comments on every step:

| File | Scenario |
|---|---|
| `birth-yo.keys` | `tests/birth-keys.txt` with the name `Пётр Ёжиков` typed in |
| `output-files.keys`, `output-files.prf` | the files that the game writes for the player, on the reference savefile; the pref file of the player before the run |
| `birth-aragorn.keys` | a new character, the dump to `дамп.txt`, the screenshot to `снимок.html` |
| `load-aragorn.keys` | the savefile of `-uАрагорн` with `Арагорн.prf` |
| `layout.keys` | commands and answers typed in the Russian keyboard layout, on the reference savefile |

In `layout.keys` a line `#= TEXT` or `#! TEXT` after a step says that
the screen after that step has, or has not, `TEXT` on one of its lines.
`ptyrun.py` skips them as comments; `tests/run-all.sh` (`check.py
screens`) reads them and the `--screen-out` file of the run, where the
screen after step N is the one taken before step N + 1 (or the final
one).


## Sanitizers

AddressSanitizer and UndefinedBehaviorSanitizer of GCC work on macOS
(`gcc-16`) and in the Linux container.  Build the game with them in a
copy of the tree (made as in step 2 under "Linux container"), so that
the objects of the normal build are not mixed in.  From the top of the
tree (in the container from `/src`, with `git -c safe.directory=/src`:
`/build` has no `.git`):

```
SAN=$(mktemp -d "${TMPDIR:-/tmp}/san.XXXXXX")
git ls-files -z --cached --others --exclude-standard |
    tar --null -T - -cf - | tar -xpf - -C "$SAN"
cd "$SAN"
CC=gcc-16 ./configure        # on Linux: ./configure
ASAN_OPTIONS=detect_leaks=0 make \
    CFLAGS="-O1 -g -fno-omit-frame-pointer -fsanitize=address,undefined" \
    LDFLAGS="-fsanitize=address,undefined"
```

- The character set options stay: they are not in `CFLAGS` (see
  `BUILDING.md`).  `src/lua/` gets the sanitizers too.
- make runs the `tolua` that it has built to generate `src/l-*.c`.
  `tolua` leaks memory, and on Linux AddressSanitizer checks for leaks
  by default; without `detect_leaks=0` that fails the build.

The sanitizers report to the standard error, which is the terminal of
the game, where curses draws over the reports.  So start the game
through a script that sends its standard error to a file:

```
printf '#!/bin/sh\nexec %s "$@" 2>>%s\n' \
    "$SAN/src/angband" "$SAN/stderr.txt" >"$SAN/game"
chmod +x "$SAN/game"
tests/ptyrun.py --game "$SAN/game" --lib "$SAN/lib" \
    --locale ru_RU.KOI8-R --encoding koi8-r \
    --env ASAN_OPTIONS=detect_leaks=0 \
    --env UBSAN_OPTIONS=print_stacktrace=1 ...
```

- Read that file; the exit status says little.
  UndefinedBehaviorSanitizer reports and goes on.  AddressSanitizer
  stops the game at the first error: on macOS with `abort()`, and then
  the game's own SIGABRT handler (`handle_signal_abort()` in
  `src/files.c`) quits with status 0.
- The option `log_path` (`ASAN_OPTIONS=log_path=DIR/asan`, the same in
  `UBSAN_OPTIONS`) works on macOS, but not on Linux.  With GCC 14 there,
  in a program with both sanitizers, UndefinedBehaviorSanitizer writes
  to the standard error whatever its `log_path` says, and
  AddressSanitizer writes to the `log_path` of `UBSAN_OPTIONS` and
  ignores its own.

The game is much slower with the sanitizers: give it a longer pause
before the first key (`\p{15}` instead of `\p{3}`) and after the steps
that do much work, and use `--delay 1.0`.

Known reports, all of them from UndefinedBehaviorSanitizer in Lua 5.0.1
(`src/lua/`), old and not fixed:

| Place | Report | When |
|---|---|---|
| `ltable.c:330` (`luaH_new`) | member access within misaligned address 0xbebebebebebebebe for type 'union GCObject' | every run of the game and of `tolua` |
| `lfunc.c:52` (`luaF_findupval`), `lfunc.c:68` (`luaF_close`) | member access within null pointer of type 'union GCObject' | the same |
| `lstring.c:83` (`luaS_newlstr`) | null pointer passed as argument 1, which is declared to never be null | `tolua` during the build, Linux only: `memcmp()` gets a null pointer, and glibc declares its arguments non-null, macOS does not |

Task T2.3 found no other reports with a new character with random
artifacts (the birth option `birth_rand_artifacts`), the artifact
spoiler of the debug commands, and the savefile loaded again, on macOS
and on Linux.


## Reference data

Made by task T0.3 from the unmodified game: the KOI8-R sources and `lib/`
as imported in task T0.1 (commit `094e877`), built with `./configure &&
make` in a temporary copy of the tree.  The copy had one change, which
is not committed: `src/main.c` asks for the locale `ru_RU.KOI8-R`
instead of `ru_RU.koi8r`.
macOS knows only the first name; without the change the game stays in
the C locale and cannot read its data (the first example under
"Examples" above).  Task T6.2b changed one byte in each of
`object.raw` and `monster.raw` (see "Two typos fixed in task T6.2b"
below).

From task T3.1 on, the text files of `lib/` are UTF-8, and `my_fgets()`
(`src/util.c`) converts every line to KOI8-R as it reads it, so the
data caches of the current game still match this reference.  From
task T3.2 on, the Lua scripts of `lib/script/` are UTF-8 too:
`script_do_file()` (`src/script.c`) reads a whole script and converts
it to KOI8-R before Lua compiles it.  The scripts do not go into the
data caches.

| File | What it is |
|---|---|
| `tests/birth-keys.txt` | keys that create a female human mage named "Test", save the game and quit; every step is commented |
| `tests/ref-raw/*.raw` | the 13 data caches `lib/data/*.raw`, with bytes 40-71 set to zero |
| `tests/ref-raw/SHA256SUMS` | SHA-256 of these 13 files |
| `tests/ref-save/501.Test` | the savefile made with `tests/birth-keys.txt` |

### Two typos fixed in task T6.2b

In two lines of `lib/edit` the translation had a Latin letter in place
of a Cyrillic one.  Task T6.2b fixed them and replaced `object.raw` and
`monster.raw` (and their lines in `SHA256SUMS`) with the files of the
fixed game, bytes 40-71 set to zero as before.  Each file differs from
the one of the unmodified game in one byte (counted from 0):

| File | Byte | Unmodified game | From task T6.2b | Source line |
|---|---|---|---|---|
| `object.raw` | 48382 | 0x43, Latin `C` (`Cтабильности`) | 0xF3, KOI8-R `С` (`Стабильности`) | `lib/edit/object.txt`, `N:170`: the amulet of Sustenance |
| `monster.raw` | 112490 | 0x63, Latin `c` (`Гигантcкий жук`) | 0xD3, KOI8-R `с` (`Гигантский жук`) | `lib/edit/monster.txt`, `D:` of monster 327, `жук смерти` (Death watch beetle) |

The game keeps names and texts in KOI8-R, one byte a letter, so the
length of the files and every other byte stayed the same.  The other 11
files are still the ones task T0.3 made.  The savefile did not change:
it stores the index of an object kind or a monster, not its name.

The files of the unmodified game are in the git history, up to commit
`51c8005`.  To see the difference:

```
OLD=$(mktemp -d)
git archive 51c8005 tests/ref-raw | tar -x -C "$OLD"
cmp -l "$OLD/tests/ref-raw/object.raw" tests/ref-raw/object.raw
cmp -l "$OLD/tests/ref-raw/monster.raw" tests/ref-raw/monster.raw
```

`cmp -l` prints one line for each file: the byte counted from 1 and the
old and new values in octal (`48383 103 363` and `112491 143 323`).
`tests/compare-raw.sh DIR "$OLD/tests/ref-raw"` compares the files of a
game in DIR with the old reference.

### Pointers in the .raw headers

A `.raw` file starts with the `header` struct of `src/init.h`, which
`init_info()` in `src/init2.c` writes as it is in memory.  On a 64-bit
system the header is 72 bytes (`u32b` is `unsigned long` there, 8 bytes),
and bytes 40-71 are four pointers: `info_ptr`, `name_ptr`, `text_ptr`
(heap memory) and `parse_info_txt` (a function).  They mean nothing
outside the process that wrote the file.  Address space layout
randomization changes them on every run, and another build has other
code addresses anyway.  The rest of the file is the same in every run,
whatever the `--locale`: the unmodified game sets its own locale, and
from task T2.2 on the game reads its data with its own KOI8-R
character tables.

So `compare-raw.sh` does not compare these bytes.  The reference files
have zeros there, so that the reference made again has the same SHA-256
sums (see below).

### Making the reference data again

The reference comes from the unmodified game, that is from commit
`094e877` (task T0.1), not from the current tree: the later tasks change
the game, and from task T1.1 on `configure` wants GCC.  From the top of
the working tree:

```
REF=$(mktemp -d)
git archive 094e877 | tar -x -C "$REF"
(cd "$REF" &&
    LC_ALL=C sed -i.orig 's/ru_RU\.koi8r/ru_RU.KOI8-R/' src/main.c &&
    ./configure && make)
python3 - "$REF/lib/edit" <<'EOF'
import sys
for name, old, new in [('object.txt', 'N:170:Cтабильности', 'N:170:Стабильности'),
                       ('monster.txt', 'D:Гигантcкий', 'D:Гигантский')]:
    path = sys.argv[1] + '/' + name
    data = open(path, 'rb').read()
    old, new = old.encode('koi8_r'), new.encode('koi8_r')
    if data.count(old) != 1:
        sys.exit(path + ': the typo is not there')
    open(path, 'wb').write(data.replace(old, new))
EOF
tests/ptyrun.py --game "$REF/src/angband" --lib "$REF/lib" \
    --locale ru_RU.KOI8-R --encoding koi8-r \
    --keys-file tests/birth-keys.txt --timeout 60 \
    --expect 'Провалы Ангбэнда' --expect 'Сохранение... сделано.' \
    --keep-lib "$REF/run" -- -mgcu -n -uTest
```

- `git archive` gives every file the same modification time, the time
  of the commit.  So `make` finds `configure` and the `Makefile.in`
  files up to date and does not run autoconf and automake.
- The `configure` of that commit does not check the character set
  options of the compiler, so a plain `./configure` builds the game
  with Apple clang on macOS too.
- The commit has no `tests/`: `ptyrun.py`, `birth-keys.txt` and
  `compare-raw.sh` come from the working tree.
- The `python3` script makes the two fixes of task T6.2b (see "Two
  typos fixed in task T6.2b") in the copy.  The files of `lib/edit` are
  KOI8-R in that commit, so the script works on bytes.  The commit has
  no `.raw` files, and the game makes them from `lib/edit` on its first
  run, so the fixes must come before it.  Without them the result
  matches the reference of commit `51c8005`: `compare-raw.sh` reports
  `same` for 11 files and `DIFFERENT` for `object.raw` (first difference
  at byte 48382) and `monster.raw` (byte 112490).

`tests/compare-raw.sh "$REF/run/data"` then reports `same` for all 13
files: apart from the header pointers, the result does not change from
run to run.

To replace the reference, first set the pointers in the new files to
zero:

```
python3 - "$REF"/run/data/*.raw <<'EOF'
import struct, sys
for name in sys.argv[1:]:
    with open(name, 'r+b') as f:
        if struct.unpack('<Q', f.read(16)[8:])[0] != 72:
            sys.exit(name + ': not a 72-byte .raw header')
        f.seek(40)
        f.write(bytes(32))
EOF
```

Then copy these files to `tests/ref-raw/` and write the sums there with
`shasum -a 256 *.raw > SHA256SUMS` (on Linux: `sha256sum`);
`shasum -a 256 -c SHA256SUMS` (`sha256sum -c`) checks them.

### The savefile

`tests/ref-save/501.Test` holds the character made by
`tests/birth-keys.txt` with the build above: Test, a female human mage of
level 1, in the town.

- The game names a savefile `lib/save/<uid>.<name>` (`process_player_name()`
  in `src/files.c`; `SAVEFILE_USE_UID` is defined on Unix).  `<uid>` is
  the user ID of whoever runs the game: 501 is the first user on macOS.
  `<name>` comes from `-u<name>` (without it, from the login name), not
  from the name typed during character creation.  The file itself holds
  no user ID, so another user copies it to `lib/save/$(id -u).Test` (in a
  container that runs as root: `0.Test`) and starts the game with
  `-uTest`.
- A Russian `<name>` stays Russian: the file name is UTF-8 in any
  locale (`-uАрагорн` gives `lib/save/501.Арагорн`).  The game reads
  `-u<name>` in the character set of the locale, as the terminal sends
  it (`koi8_from_locale()` in `src/z-koi8.c`), and keeps the name in
  KOI8-R; `path_build_text()` in `src/util.c` turns it into the UTF-8
  file name, as it does for `<name>.prf`, `<name>.txt` and the file
  names typed in the game.  In `<name>` (and so in `<name>.prf` and
  `<name>.txt`) a character that is not a letter or a digit becomes
  `_`.
- Running `birth-keys.txt` again gives another savefile, so the file is
  for load tests, not for comparison.  The game seeds its random number
  generator from the time and the process ID (`play_game()` in
  `src/dungeon.c`), so every run rolls other stats, gold, history, town
  and shop stock.  The file also records the time it was saved, and its
  bytes are XOR-chained, so two files differ from the first changed byte
  on.  Only what the keys choose stays the same: name, sex, race and
  class.

Load it with the build above.  `C` opens the character screen, `c` asks
for a new name with the current one as the default, and Escape cancels:

```
cp -R "$REF/lib" "$REF/lib-save"
cp tests/ref-save/501.Test "$REF/lib-save/save/$(id -u).Test"
tests/ptyrun.py --game "$REF/src/angband" --lib "$REF/lib-save" \
    --locale ru_RU.KOI8-R --encoding koi8-r \
    --keys '\p{3}\s' --keys C --keys c --keys '\e' --keys '\e' \
    --keys '^x' --keys '\p{2}\e' --timeout 60 \
    --expect 'Введите имя для вашего героя: Test' --expect 'Класс  Маг' \
    -- -mgcu -uTest
```

The name line of the character sheet itself (`Имя    Test`) is garbled in
this build on macOS.  The town walls are the byte 0x91
(`lib/pref/font-gcu.prf`), which is not printable in the macOS locale
`ru_RU.KOI8-R`, so curses prints it as `~Q`, two cells instead of one.
The map on the screen no longer matches what the game thinks is there,
and the sheet is drawn over the map by changing only the cells the game
thinks are different.  The name prompt is drawn on the message line,
which has no walls.  The current game (from task T4.2) loads the
savefile the same way, and draws the walls in one cell each: `▒` in a
UTF-8 terminal, `#` in the KOI8-R locale of macOS (see "The locale").


## Linux container

```
tests/linux/run.sh [--out DIR] [--] [COMMAND]...
```

Builds the game and runs tests in a Linux container: Debian stable
(`debian:stable-slim`) with gcc, make, ncurses, python3 and the locales
`ru_RU.UTF-8` and `ru_RU.KOI8-R` (`tests/linux/Dockerfile`).  It needs
Docker.  On macOS, Colima with the `docker` client is enough: run.sh
uses the classic `docker build`, buildx is not needed.  The repository
must be inside the home directory, because by default Colima shares
only that with the containers; for a repository elsewhere `docker run`
stops with "bind source path does not exist".

### What it does

1. Builds the image `angband-utf8-test` from `tests/linux/Dockerfile`
   (`docker build`; its output is shown only if it fails).  The first
   build downloads about 90 MB of Debian packages and takes several
   minutes; after that the image comes from the cache in a second or
   two.
2. Starts a container (`docker run --rm`, without network) with the
   repository mounted read-only at `/src`, and copies the files that
   git knows (tracked files, and untracked files that are not ignored)
   to `/build` with `tar`, which keeps the modification times.  At the
   top of a tree the same copy is made by

   ```
   git ls-files -z --cached --others --exclude-standard |
       tar --null -T - -cf - | tar -xpf - -C DIR
   ```

   `git clone` does not keep the modification times, and `rsync` on
   macOS (openrsync) rounds them to whole seconds; then `make` may find
   `configure` or a `Makefile.in` out of date (see the next step).
   Build products of the host (Makefiles with host paths, macOS object
   files) are ignored files, so they are not copied.
3. Runs `./configure && make` in `/build`.  The output goes to
   `$OUT/build.log`; if the build fails, the end of the log is printed.
   Then it checks that the build changed none of the copied files (size
   and modification time).  It would if make remade `configure`,
   `aclocal.m4`, a `Makefile.in` or `src/autoconf.h.in` with the
   autoconf and automake of the container (2.72 and 1.17), which are
   not the versions that made the files in git (2.73 and 1.20).  With
   the modification times kept, make has no reason to do that.  (If it
   tries, the log shows `missing aclocal-1.20` or the like.)  From task
   T6.3 on, `configure.in` calls `AM_MAINTAINER_MODE`, so the Makefiles
   have no rules to remake these files at all, and a fresh `git clone`
   builds too (see `BUILDING.md`, "A fresh clone and the generated
   files"); the check stays as a guard.
4. Runs every COMMAND with bash (`eval`) in `/build`, in order, and
   prints a summary.  A failed command does not stop the others.
   Without COMMAND it runs the smoke test (below); the word `smoke`
   stands for it among other commands.

Ctrl-C stops the run, the container included.  The repository is
mounted read-only, so a run cannot change it.  The game creates
`~/.angband/Angband` in the home directory of root in the container
(see "What it does" under `tests/ptyrun.py`); that goes away with the
container.

In the container:

- `/build` is the built copy of the tree; the commands run there.
- `$OUT` (`/out`) is a directory for results: `build.log`, and `smoke/`
  from the smoke test.  The container cannot write to the host, so
  `--out DIR` brings `$OUT` back as a tar stream on the standard output
  of the container; then the log of the run goes to the standard
  error.
- Everything runs as root, UID 0, so the savefile for `-uTest` is
  `lib/save/0.Test` (see "The savefile").
- `LANG` is `C.UTF-8` for the tools.  `ptyrun.py` sets the locale of
  the game from `--locale` as usual.
- `ANGBAND_TREE_FILES` names the list of the files that were copied to
  `/build` (NUL-separated, from `git ls-files`), for commands that copy
  the tree again (the check `install` of `run-all.sh`).

| Option | Meaning |
|---|---|
| `--out DIR` | copy `$OUT` of the container to DIR after the run (DIR must not exist) |
| `-h`, `--help` | show the usage |

| Exit status | Meaning |
|---|---|
| 0 | the build and every command passed |
| 1 | some command failed |
| 2 | usage error, or the image, the copy or the build failed (the build fails also if it changed a copied file), or the run was interrupted |

### The smoke test

The smoke test is three shell functions of `run.sh`; a command can call
them by name too.  The game writes its text in the character set of the
terminal (see "The locale"): `smoke_birth` runs it in a UTF-8 terminal,
the default of `ptyrun.py`, with `--strict`, and `smoke_save` in a
KOI8-R terminal (`--locale ru_RU.KOI8-R --encoding koi8-r`).  (Before
task T4.2 both ran in KOI8-R, because the game wrote KOI8-R whatever
the locale.)

| Step | What it does |
|---|---|
| `smoke_birth` | `tests/birth-keys.txt` with `-mgcu -n -uTest`: the game parses `lib/edit/*.txt`, writes `lib/data/*.raw`, creates a character, saves and quits.  Expects `Провалы Ангбэнда`, `Сохранение... сделано.` and the walls of the town, `▒▒▒▒▒`, and output that is all UTF-8; keeps the lib copy in `$OUT/smoke/birth-lib` |
| `smoke_raw` | `tests/compare-raw.sh $OUT/smoke/birth-lib/data` |
| `smoke_save` | loads `tests/ref-save/501.Test`, copied as `lib/save/0.Test`, with the keys from "The savefile"; expects `Введите имя для вашего героя: Test`, `Класс  Маг` and `▒▒▒▒▒` (the walls, the KOI8-R byte 0x91) |

The raw output and the screens of the game are in `$OUT/smoke/*.out`
and `$OUT/smoke/*.screens`.  The whole run takes about 45 seconds:
the build 16, `smoke_birth` 18, `smoke_save` 10.

### Examples

```
tests/linux/run.sh                      # build, then the smoke test
tests/linux/run.sh --out ~/linux-run    # the same, and keep $OUT
tests/linux/run.sh tests/unit/run.sh smoke   # unit tests, smoke test
tests/linux/run.sh smoke 'grep -c warning: "$OUT/build.log"'
```

Every COMMAND is one argument, so quote it for the shell of the host.
In single quotes `$OUT` reaches the container as it is.

### Linux and macOS

Found in task T0.5 with the unmodified game in the container (Debian
13, glibc 2.41, ncurses 6.5, gcc 14.2):

- `src/main.c` asks for the locale `ru_RU.koi8r`.  glibc finds
  `ru_RU.KOI8-R` under that name (it normalizes the codeset part), so
  on Linux the unmodified game loads its data and runs in KOI8-R,
  whatever `LANG` and `LC_ALL` say (`--locale C` too).  macOS does not
  know the name, and the game stays in the C locale (see "Examples"
  under `tests/ptyrun.py`).  From task T2.4 on, the game takes the
  locale from the environment on both systems (see "The locale" under
  `tests/ptyrun.py`).
- The data caches made on Linux are the same as the reference made on
  macOS: `compare-raw.sh` reports `same` for all 13 files.  The
  reference savefile loads.
- The game prints every byte with `waddch()` of the narrow ncurses
  (`-lncurses`; from task T4.1 on the game is linked with ncursesw, and
  from task T4.2 on it prints wide characters, see "The locale").  In the KOI8-R locale of glibc all bytes 0x80-0xFF are
  printable, so ncurses writes them as they are.  The walls of
  `lib/pref/font-gcu.prf` (0x90, 0x91) take one cell each and the map
  is right, unlike macOS, where they come out as `~Q` (see "The
  savefile").  For a row of walls ncurses sends the byte once and then
  `ESC [ n b` (repeat); `ptyrun.py` handles that.
- In the C locale this ncurses writes the bytes 0xA0-0xFF (among them
  the letters, ё and Ё) as they are, and 0x80-0x9F as `~@` to `~_`, two
  cells each; it never uses the `M-` notation.  To run the unmodified game in the C
  locale on Linux, hide the locales from it with `--env
  LOCPATH=/nonexistent` (with `LOCPATH` set, glibc does not use its
  locale archive).  It then stops at `terrain.txt`, as on macOS.  From
  task T2.2 on the game loads its data there too, and the data caches
  are the same as the reference.  From task T2.4 on, `--locale C` is
  enough, and the game warns first that the locale has no Cyrillic
  letters.
- At the end of the output Linux reports `EIO` instead of end of file.
  `ptyrun.py` takes it for end of file: it reads the output to the end
  (the terminal reset of `endwin()` included) and finishes as soon as
  the game exits.
