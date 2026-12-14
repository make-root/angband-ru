# Character sets in Angband 3.0.5r-utf8

The Russian translation of Angband 3.0.5 (3.0.5r) was written for
KOI8-R: its sources, data files and scripts were KOI8-R, and it wrote
KOI8-R bytes to the terminal and into its files.  Version 3.0.5r-utf8
keeps KOI8-R inside the game and uses UTF-8 everywhere outside it.
This file describes how, for those who change the code, the data files
or the scripts.  How to build the game is in `BUILDING.md`.

Contents:

- The approach: KOI8-R inside, UTF-8 at the edges
- Where text is converted
- The module z-koi8
- Characters that KOI8-R does not have
- The terminal
- Rules for the C sources
- Rules for the data files and the Lua scripts
- Unused C copies of the scripts
- The reference data caches


## The approach: KOI8-R inside, UTF-8 at the edges

```
C sources (UTF-8)          --gcc -fexec-charset=KOI8-R-->  program (KOI8-R constants)
lib/ text files (UTF-8)    --my_fgets()---------------->  memory: KOI8-R
lib/script/*.lua (UTF-8)   --script_do_file()---------->  memory: KOI8-R
memory                     --table of wide characters-->  curses --> terminal (UTF-8, KOI8-R ...)
keyboard                   --get_wch(), table---------->  a KOI8-R byte
memory                     --text_fprintf() ...-------->  dumps, HTML, spoilers, pref files (UTF-8)
memory                     --path_build_text()--------->  file names (UTF-8)
memory                     --koi8_locale_fputs()------->  stderr (the character set of the locale)
```

- **Inside, the game's text is KOI8-R**: one byte is one letter and one
  cell of the screen, as in 3.0.5r.  So the code that works on bytes of
  text did not change: the declension of names (`util.c`), the
  generator of artifact names (`randart.c`), the screen (`z-term.c`)
  and the format of the savefiles.  The data caches `lib/data/*.raw`
  made from the UTF-8 files are byte for byte those of 3.0.5r (see "The
  reference data caches").
- **Everything outside is UTF-8**: the C sources, every text file of
  `lib/` (only the Windows fonts `lib/xtra/font/*.fon` are binary), the
  Lua scripts, the documents, and every text file that the game writes.
  The terminal gets the character set of the locale, which is usually
  UTF-8 too.
- **The conversion is in one module**, `src/z-koi8.c`, and it is called
  only where text comes into the game or goes out of it.
- **The character classes and the case of letters come from tables of
  that module**, not from the C library: `a_isalpha()`, `a_toupper()`
  and the other wrappers of `src/z-util.c` call `koi8_isalpha()`,
  `koi8_toupper()` and so on, which give the same answers in every
  locale (the C libraries of macOS and glibc give different ones, and
  none right for KOI8-R in a UTF-8 locale).

The other way, UTF-8 inside as in Angband 4.2, would have meant
changing all the code that counts letters by bytes.


## Where text is converted

| Point | Where | How |
|---|---|---|
| Text files of `lib/` (`edit`, `file`, `help`, `info`, `pref`, `user`) and the files that the game writes and reads back | `my_fgets()` in `src/util.c` | `koi8_line_from_utf8()`: UTF-8 to KOI8-R, a byte order mark skipped, tabs expanded by characters, control characters dropped |
| Lua scripts `lib/script/*.lua` | `script_do_file()` in `src/script.c` | the whole file is read, a byte order mark skipped, converted with `koi8_from_utf8()`, and given to Lua with `luaL_loadbuffer()` |
| The screen | `Term_text_gcu()` in `src/main-gcu.c` | every byte is a wide character from the table `gcu_wchars`, made by `koi8_locale_wchars()` at start-up, written with `mvwaddnwstr()`; curses writes it in the character set of the terminal |
| The keyboard | `gcu_get_key()` in `src/main-gcu.c` | `get_wch()` gives a wide character of the locale; `koi8_from_locale_wchar()` makes it a KOI8-R byte, or drops a character that the game does not have |
| Text files that the game writes | `src/files.c` (character dump `file_character()`, HTML screenshot `html_screenshot()` with `charset=utf-8`), `src/cmd4.c` (pref file dumps, the temporary files of the knowledge menus, `remove_old_dump()`), `src/wizard1.c` (spoilers), `text_out_to_file()` and `my_fputs()` in `src/util.c` | `text_fprintf()`, `text_vfprintf()`, `text_fputs()`, `text_fputc()` instead of `fprintf()`, `fputs()`, `fputc()`: KOI8-R to UTF-8 |
| Messages on stderr | `plog()` in `src/z-util.c` (and so `quit()` and `core()`), the fallback for the errors of Lua in `script_do_file()` | `koi8_locale_fputs()`: in the character set of the locale, not UTF-8, because they go to the terminal |
| File names made from the game's text | `path_build_text()` in `src/util.c`: the savefile (`process_player_name()` in `src/files.c`), `<name>.prf`, `<name>.txt`, the pref files of `process_pref_file()`, the dumps of `src/cmd4.c`, the help files, the file names typed by the player | the name (KOI8-R) becomes UTF-8; the directory, which comes from the system, is used as it is; a path that does not fit gives "", not a path cut in the middle of a character |
| The command line and the user database | `-u<name>` and `-d` in `src/main.c`, `user_name()` in `src/util.c` | `koi8_from_locale()`: from the character set of the locale to KOI8-R; the paths of `-d...=` themselves are used as they are, only the messages about them are converted |
| Paths in messages | `init_info()`, `init_angband()` in `src/init2.c`, `process_pref_file_aux()` and `html_screenshot()` in `src/files.c` | `koi8_from_utf8()` before a path goes into the game's text |

Binary files are not converted: the savefiles (`src/save.c`,
`src/load.c`), the high scores `lib/apex/scores.raw` and the data
caches `lib/data/*.raw` hold KOI8-R bytes, as in 3.0.5r.  So the
savefiles of 3.0.5r load in this version unchanged.


## The module z-koi8

`src/z-koi8.h` describes every function; `src/z-koi8.c` needs nothing
of the game but `src/h-basic.h`, and `tests/unit/` tests it.  The
groups:

- **Characters**: `koi8_to_ucs()` (a KOI8-R byte to its code point),
  `ucs_to_koi8()` (a code point to its byte, or -1),
  `ucs_to_koi8_fallback()` (the same, with the replacements below).
- **Strings**: `koi8_from_utf8()` and `koi8_to_utf8()`, with the length
  of the whole result returned, so a cut result can be seen.
  `KOI8_UTF8_MAX` (3) is the most bytes that a KOI8-R character takes
  in UTF-8.
- **Lines of text files**: `koi8_line_from_utf8()`, which `my_fgets()`
  calls.
- **Writing text files**: `text_fprintf()`, `text_vfprintf()`,
  `text_fputs()`, `text_fputc()`.  Widths and precisions of the format
  (`%-30s`) count KOI8-R bytes, that is characters, so the columns stay
  right in UTF-8.
- **Character classes and case**: `koi8_isalpha()`, `koi8_isupper()`,
  `koi8_islower()`, `koi8_isprint()`, `koi8_toupper()`,
  `koi8_tolower()`, and `koi8_letter_index()` for the name generator of
  `src/randart.c`.  They look only at the low 8 bits, so a signed
  `char` may be passed.
- **The character set of the locale**: `koi8_codeset_has_cyrillic()`,
  `koi8_locale_has_cyrillic()` (see "The terminal").
- **The characters of the terminal**: `koi8_to_ascii()`,
  `koi8_locale_wchar_is_unicode()`, `koi8_locale_wchars()`,
  `koi8_from_locale_wchar()`.
- **Messages to the terminal**: `koi8_locale_fputs()`.
- **Text from the command line**: `koi8_from_locale()`.


## Characters that KOI8-R does not have

The game can hold only the characters of KOI8-R: ASCII, the Russian
letters with ё and Ё, box drawing, blocks and shades (`░▒▓█`), and the
signs `° ² · ÷ ≤ ≥ ≈ √ ©`, the no-break space and a few more.  It has
no `« » „ “ ” — – № …`, no Ukrainian letters and no Latin letters with
diacritics.

When text comes in (a data file, a script, a key, the command line in
a UTF-8 locale), such a character is replaced without a message
(`ucs_to_koi8_fallback()`):

| Character | Becomes |
|---|---|
| `« » „ “ ”` | `"` |
| `‘ ’` | `'` |
| `— –` | `-` |
| `№` | `N` |
| any other | `?` |

Bytes that are not valid UTF-8 become `?` too, one for each broken
sequence.  The data files of the game have none of these characters.

So text that goes out again has lost them.  For example, when the game
dumps options, keymaps or macros into an existing pref file, it copies
the lines of the player outside its own blocks through `my_fgets()`
(`remove_old_dump()` in `src/cmd4.c`): Russian text stays as it was,
but `«»` become `"`, `—` becomes `-`, `€` becomes `?`, and tabs become
spaces (the last as in 3.0.5r).

A pref file of 3.0.5r is KOI8-R.  Read as UTF-8, its Russian comments
become `?`, and are lost when the game writes into the file; its
settings are ASCII and still work.  Convert such files once:
`iconv -f KOI8-R -t UTF-8 old.prf > new.prf`.


## The terminal

`src/main.c` sets the locale from the environment
(`setlocale(LC_CTYPE, "")`), and curses writes the wide characters of
the game in its character set.

- **The table.**  `koi8_locale_wchars()` gives the wide character for
  every KOI8-R byte.  Where `wchar_t` is Unicode (glibc always; macOS in
  the UTF-8 locales) it is the code point of the byte, if the locale can
  write it.  Where it is not, it is found with iconv(3) in the character
  set of the locale (`nl_langinfo(CODESET)`) and checked both ways.
  The character must be printable and take one cell.
- **The ASCII replacements** (`koi8_to_ascii()`).  A byte that the
  terminal cannot show gets a similar ASCII character, one cell as the
  byte: `#` for blocks and shades (the walls), `-`, `|`, `=`, `+` for
  the lines and corners of frames, `?` for letters.  So the map keeps
  its layout in any locale.
- **The single-byte locales of macOS** (`ru_RU.KOI8-R`, `ru_RU.CP1251`,
  `ru_RU.ISO8859-5` and others).  There `wchar_t` is the byte of the
  character set itself, not Unicode, and the KOI8-R locale takes the
  box drawing characters, blocks and signs (0x80-0xBF but ё and Ё) for
  control characters.  So the letters come out in the character set of
  the terminal, through iconv, and the walls and frames as their ASCII
  replacements.  The keyboard uses the same table backwards
  (`koi8_from_locale_wchar()`).  In glibc the KOI8-R locale shows every
  byte as itself.
- **A locale without Cyrillic letters.**  Before it sets up the screen,
  `main()` asks `koi8_locale_has_cyrillic()`: `wctomb()` of U+0430 that
  `mbtowc()` turns back into U+0430, or a character set that
  `koi8_codeset_has_cyrillic()` knows (the single-byte locales of macOS
  pass only so).  If not (C, POSIX, Latin-1 ...), the game prints a
  warning in English, waits for Enter and goes on; the letters are
  then `?`.
- **The pseudo-graphics mode `-g`.**  The map then uses
  `lib/pref/graf-gcu.prf`, whose bytes above 0x7F stand for line
  drawing characters of curses (ACS).  Letters have bytes above 0x7F
  too, so `Term_text_gcu()` draws ACS only for the cells that have the
  graphics flag (`Term->scr->g`, set by `src/cave.c`); every other byte
  is a character of the table.  The front-end sets the flag `graf_text`
  of its term, so that `Term_fresh_row_text()` in `src/z-term.c` draws a
  cell again when only its graphics flag changed.
- **stderr.**  `koi8_locale_fputs()` writes the messages of `plog()` and
  `quit()` with the same table: UTF-8 in a UTF-8 locale, KOI8-R in a
  KOI8-R one, `?` for the letters in the C locale.


## The Russian keyboard layout

A key of the Russian layout comes as the KOI8-R byte of its letter
(the keyboard in "Where text is converted"), which is no command.  So
`lib/pref/keys-ru.prf`, which `lib/pref/pref-gcu.prf` includes, maps
every Russian letter (`C:0:ш`, `C:1:ш` ...) to what the Latin key of the
same place does in each keyset: the key itself, or its keymap from
`lib/pref/pref.prf`.  Keymaps apply only in `request_command()` and to
the directions of `target_dir()`, so text typed at a prompt keeps its
letters.  The questions that take `y` for "yes" (`get_check()` in
`src/util.c`, the option menu in `src/cmd4.c`, the monster recall in
`src/cmd3.c`) also take the letter of that key, `н` (and `Н` where `Y`
is "yes" too): `KEY_IS_YES()`, `KEY_RU_YES` and `KEY_RU_YES_CAP` in
`src/defines.h`, written as the bytes `0xCE` and `0xEE`.  The check
`layout` of `tests/run-all.sh` tests both.


## Rules for the C sources

The C sources are UTF-8 and are compiled with
`-finput-charset=UTF-8 -fexec-charset=KOI8-R` (see `BUILDING.md`), so a
string or character constant becomes KOI8-R bytes.

- **Use only characters of KOI8-R in string and character constants.**
  For anything else GCC on Linux (glibc) stops with "converting to
  execution character set", but GCC on macOS quietly puts something
  else in its place: it uses the iconv of the system, which makes
  `"«а»"` into `"<<а>>"`, `№` into `No` and `—` into `-` without a
  warning.  So build new text on Linux too (`tests/linux/run.sh`).
- **Check all characters of the sources**, comments included, with
  Python, from the top of the tree:

  ```
  python3 -c 'import sys
  for f in sys.argv[1:]:
      try: open(f, "rb").read().decode("utf-8").encode("koi8_r")
      except UnicodeError as e: print(f, e)' src/*.c src/*.h
  ```

  It prints nothing if every file is UTF-8 and has only characters of
  KOI8-R.
- **The game's text is KOI8-R everywhere in memory.**  Text that comes
  from outside (a file, the terminal, the command line, the system)
  must be converted where it comes in, and text that goes out where it
  goes out, with the functions of `src/z-koi8.h` (see "Where text is
  converted").  Write text files with `text_fprintf()` and its
  siblings, not `fprintf()`; build file names from the game's text with
  `path_build_text()`, not `path_build()`; write messages to the
  terminal through `plog()`.
- **Character classes**: use `a_isalpha()` and the other `a_*`
  functions of `src/z-util.c`, not `<ctype.h>`.
- **Test data in C** (`tests/unit/*.c`) writes bytes above 0x7F as `\x`
  escapes, so that the test sources are ASCII (see "Text in the tests"
  in `tests/README.md`).


## Rules for the data files and the Lua scripts

- The text files of `lib/` are UTF-8 and may have only characters of
  KOI8-R; any other is replaced when the game reads it (see
  "Characters that KOI8-R does not have").  A byte order mark at the
  start is allowed.  Tab stops are every 8 characters.  The Python
  check above works for them too, for example on `lib/edit/*.txt`.
- The same goes for the Lua scripts `lib/script/*.lua`, which
  `script_do_file()` converts as a whole before Lua compiles them.
  Mind the quotation marks: `«` and `»` become `"`, and inside a Lua
  string in double quotes that `"` ends the string, which is a syntax
  error.  Write `«»` only in strings in single quotes (`'…'`) or long
  brackets (`[[…]]`), or write `"` yourself.
- Lua's own `dofile` and `loadfile` read a file as it is, without the
  conversion, so the Russian text of a script loaded through them would
  reach the game as UTF-8 bytes, which it would take for KOI8-R.  The
  scripts of the game do not use them; the game loads every script with
  `script_do_file()`.


## Unused C copies of the scripts

`src/use-obj.c` (what happens when an object is used) and
`src/x-spell.c` (the names, descriptions and effects of the spells) are
compiled only without `USE_SCRIPT`, and `src/config.h` defines it.  The
game uses `lib/script/object.lua` and `lib/script/spell.lua` instead.
So these two C files are unused copies, and their texts differ from
the scripts in places (`Поиск Ловушек/Дверей` in `x-spell.c`,
`Поиск Дверей/Ловушек` in `spell.lua`).  Fix text in the scripts.


## The reference data caches

The game parses `lib/edit/*.txt` into the data caches `lib/data/*.raw`,
which hold the game's text in KOI8-R.  `tests/ref-raw/` keeps the 13
caches of 3.0.5r, and `tests/compare-raw.sh` compares a game's caches
with them, without bytes 40-71 of each file, which are pointers.
Equal caches show that reading the UTF-8 files gives the same KOI8-R
text as before.

Two of them are not those of 3.0.5r any more: two typos in `lib/edit`
(a Latin letter in a Russian word) were fixed, so `object.raw` and
`monster.raw` differ from the caches of 3.0.5r in one byte each.  The
details, and how to make the reference again, are in
`tests/README.md`, "Two typos fixed in task T6.2b" and "Making the
reference data again".
