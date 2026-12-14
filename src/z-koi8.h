/* File: z-koi8.h */

/*
 * KOI8-R and Unicode: the tables, conversion of strings between KOI8-R
 * and UTF-8, the lines of the text files, writing text files in UTF-8,
 * the character classes and case of KOI8-R, whether the character set of
 * the locale has the Russian letters, the wide characters that show
 * KOI8-R text on the terminal, and messages to the terminal and text from
 * the command line in the character set of the locale.
 *
 * The game keeps its text in KOI8-R: one byte is one letter and one
 * cell of the screen.  Text comes in and goes out as UTF-8 (the files
 * on disk, the terminal), and is converted with these functions at
 * those points.  The character classes and case come from tables of
 * this module, not from the locale.
 *
 * KOI8-R (RFC 1489):
 *   0x00-0x7F  ASCII;
 *   0x80-0xBF  box drawing, blocks, a few signs (no-break space,
 *              degree, division, less-than or equal ...), the small
 *              letter io (0xA3) and the capital letter IO (0xB3);
 *   0xC0-0xDF  the small Russian letters but io, 0xE0-0xFF the capital
 *              ones, each 0x20 above its small letter.  They are not in
 *              alphabetical order: 0xC0 is yu, 0xC1 a, 0xC2 be ... 0xDF
 *              the hard sign.
 *
 * This module needs nothing from the game but "h-basic.h".  The
 * functions of the locale need wctomb(), mbtowc(), mbrtowc() and the
 * POSIX nl_langinfo() of the C library, those of the terminal also iswprint(),
 * the X/Open wcwidth() and iconv(3) (in the C library of glibc, in
 * libiconv on macOS), and those that write files need vsnprintf() and
 * va_copy() of C99.
 */

#ifndef INCLUDED_Z_KOI8_H
#define INCLUDED_Z_KOI8_H

#include "h-basic.h"

#include <stddef.h>


/*
 * The most bytes that a KOI8-R character takes in UTF-8.  So a KOI8-R
 * string of n bytes needs at most n * KOI8_UTF8_MAX + 1 bytes in UTF-8,
 * with the final '\0'.  The other way, a UTF-8 text of n bytes never
 * gives more than n bytes of KOI8-R.
 */
#define KOI8_UTF8_MAX	3


/**** Characters ****/

/*
 * The Unicode code point of the KOI8-R byte c.  Every byte is a
 * character, so there is no error value; 0x00-0x7F are ASCII.
 */
extern u32b koi8_to_ucs(byte c);

/*
 * The KOI8-R byte (0-255) of the Unicode code point u, or -1 if KOI8-R
 * does not have that character.
 */
extern int ucs_to_koi8(u32b u);

/*
 * The KOI8-R byte of u, like ucs_to_koi8(), but a character that
 * KOI8-R does not have is replaced by a similar ASCII character:
 *   U+00AB U+00BB U+201E U+201C U+201D (the double quotation marks
 *     << >> ,, `` '')  by  '"';
 *   U+2018 U+2019 (the single quotation marks)  by  '\'';
 *   U+2014 U+2013 (em dash, en dash)  by  '-';
 *   U+2116 (numero sign)  by  'N';
 *   any other character  by  '?'.
 * So it never fails.
 */
extern byte ucs_to_koi8_fallback(u32b u);


/**** Strings ****/

/*
 * Convert the UTF-8 string src to KOI8-R in dst, which has room for
 * size bytes, and return the length of the whole result (without the
 * final '\0').
 *
 * - Every character gives one byte.  A character that KOI8-R does not
 *   have is replaced as by ucs_to_koi8_fallback().
 * - Bytes that are not valid UTF-8 give '?': a stray continuation
 *   byte, a sequence cut short, an overlong form, a surrogate, a code
 *   point above U+10FFFF, the bytes 0xC0, 0xC1, 0xF5-0xFF.  There is
 *   one '?' for every "maximal subpart", as the Unicode standard
 *   recommends: the longest start of a valid sequence, or else one
 *   byte.  For example, "\xE2\x82" (a three-byte sequence cut short)
 *   gives one '?', and "\xC0\xAF" gives two.
 * - At most size - 1 bytes of the result are written, and then '\0',
 *   so the result is always terminated.  If the return value is size
 *   or more, the result was cut.  If size is 0, nothing is written,
 *   and dst may be NULL.
 * - dst may be the same buffer as src (conversion in place): the
 *   result never takes more bytes than the text.  Other overlaps are
 *   not allowed.
 */
extern size_t koi8_from_utf8(char *dst, size_t size, cptr src);

/*
 * Convert the KOI8-R string src to UTF-8 in dst, which has room for
 * size bytes, and return the length of the whole result (without the
 * final '\0').
 *
 * - A character takes 1 to KOI8_UTF8_MAX bytes.
 * - A character is never cut: if the next one does not fit before the
 *   final '\0', the result ends before it, and nothing after it is
 *   written.  The result is always terminated.  If the return value is
 *   size or more, the result was cut.  If size is 0, nothing is
 *   written, and dst may be NULL.
 * - dst and src must not overlap.
 */
extern size_t koi8_to_utf8(char *dst, size_t size, cptr src);


/**** Lines of text files ****/

/*
 * The tab stops of koi8_line_from_utf8(): every so many characters.
 */
#define KOI8_TAB_COLUMNS	8

/*
 * Make a line of a text file, src, into a line of the game's text in dst,
 * which has room for size bytes.  src is the line as it is in the file,
 * UTF-8, without the newline.  my_fgets() of util.c reads every line of
 * the text files of the game so.
 *
 * - A byte order mark (U+FEFF, the bytes EF BB BF) at the start of src is
 *   skipped: some editors put one at the start of a UTF-8 file.
 * - The rest is converted to KOI8-R as by koi8_from_utf8(): a character
 *   that KOI8-R does not have is replaced as by ucs_to_koi8_fallback(),
 *   and bytes that are not valid UTF-8 give '?'.
 * - A tab becomes spaces up to the next tab stop, every KOI8_TAB_COLUMNS
 *   characters of the result.  The characters are counted in KOI8-R, one
 *   byte each, as on the screen, not in bytes of UTF-8.
 * - Any other character that is not printable (koi8_isprint()) is
 *   dropped: the control characters, among them the '\r' of a line that
 *   ends with "\r\n".
 *
 * Return 0, or 1 if the result is too long; then dst is "".  It is too
 * long if it has size - 1 characters or more, so one byte of dst is
 * always left over: the old my_fgets() stopped as soon as the line had
 * filled dst but for the final '\0', without looking whether the line
 * ended there, and took that for too long.  If size is 0, nothing is
 * written, and 1 is returned.
 */
extern errr koi8_line_from_utf8(char *dst, size_t size, cptr src);


/**** Writing text files ****/

/*
 * GCC checks the format and the arguments of text_fprintf() as those of
 * fprintf()
 */
#ifdef __GNUC__
# define KOI8_FORMAT_PRINTF(fmt, args) \
	__attribute__((format(printf, fmt, args)))
#else
# define KOI8_FORMAT_PRINTF(fmt, args)
#endif

/*
 * fprintf(), fputs() and fputc() of <stdio.h> in UTF-8: they take the
 * same arguments and return the same results, but the text, the game's
 * text in KOI8-R, goes into the file in UTF-8, every byte as 1 to
 * KOI8_UTF8_MAX bytes, as koi8_to_utf8() converts it.  my_fgets() of
 * util.c reads such a file back as it was (see koi8_line_from_utf8()).
 */

/*
 * fprintf(fp, fmt, ...) in UTF-8.  vsnprintf() of the C library makes
 * the result from the format and the arguments as fprintf() would, in
 * KOI8-R, and then it is converted.  So the widths and precisions of the
 * conversions ("%-30s", "%.10s") count bytes of KOI8-R, that is
 * characters: the columns are those of the same text in KOI8-R, with the
 * same number of characters in more bytes, and a precision never cuts a
 * character of UTF-8.
 *
 * The result is written whole, however long: if it does not fit in the
 * buffer of the function, it is made again in memory got for it with
 * malloc().
 *
 * Return the number of bytes written, as fprintf() does, or a negative
 * value on an error: vsnprintf() failed (an invalid conversion, a result
 * longer than INT_MAX), no memory (nothing is written in these cases),
 * writing failed, or the number of bytes does not fit in an int.
 */
extern int text_fprintf(FILE *fp, cptr fmt, ...) KOI8_FORMAT_PRINTF(2, 3);

/*
 * text_fprintf() with the arguments in a va_list, as vfprintf()
 */
extern int text_vfprintf(FILE *fp, cptr fmt, va_list vp)
	KOI8_FORMAT_PRINTF(2, 0);

/*
 * fputs(s, fp) in UTF-8.  Return a non-negative value, or EOF if writing
 * failed.
 */
extern int text_fputs(cptr s, FILE *fp);

/*
 * fputc(c, fp) in UTF-8: c is converted to an unsigned char, a KOI8-R
 * byte, so a char may be passed, signed or not.  Return that byte, 0-255,
 * or EOF if writing failed.
 */
extern int text_fputc(int c, FILE *fp);


/**** Character classes and case ****/

/*
 * The argument c is a KOI8-R byte.  Only the low 8 bits of c count, so
 * a char may be passed as it is, signed or not, and so may a byte.
 * Unlike <ctype.h> there is no EOF: -1 is the byte 0xFF (the capital
 * hard sign).
 *
 * - ASCII (0x00-0x7F) as in the C locale.
 * - Letters: the small ones are 0xC0-0xDF and 0xA3 (io), the capital
 *   ones 0xE0-0xFF and 0xB3 (IO).
 * - Printable: 0x20-0x7E and 0x80-0xFF, that is all but the control
 *   characters 0x00-0x1F and 0x7F.
 */
extern bool koi8_isalpha(int c);
extern bool koi8_isupper(int c);
extern bool koi8_islower(int c);
extern bool koi8_isprint(int c);

/*
 * The capital (koi8_toupper) or small (koi8_tolower) letter of c, or c
 * itself if it is not a letter of the other case.  The result is a
 * byte, 0-255, even when c is negative.
 */
extern int koi8_toupper(int c);
extern int koi8_tolower(int c);

/*
 * The number of a Russian letter other than io: 0-31, the same for the
 * small and the capital letter, in KOI8-R order (c - 0xC0 for the
 * small letters, c - 0xE0 for the capital ones: yu is 0, a is 1, the
 * hard sign is 31).  -1 for any other byte, io, IO and the Latin
 * letters among them.  (The name generator of randart.c numbers the
 * letters so.)
 */
extern int koi8_letter_index(int c);


/**** The character set of the locale ****/

/*
 * Whether the character set named codeset, as nl_langinfo(CODESET)
 * gives it, has the Russian letters: UTF-8, KOI8-R, KOI8-U, CP1251
 * (WINDOWS-1251), ISO-8859-5, CP866 (IBM866), CP1131 and PT154.  These
 * are UTF-8 and the single-byte Cyrillic character sets of the locales
 * of macOS.  Only the letters and digits of the name count, the case
 * of the letters does not, and a '@' ends the name: "UTF-8", "utf8"
 * and "UTF-8@latin" are the same.  FALSE for NULL and "".
 */
extern bool koi8_codeset_has_cyrillic(cptr codeset);

/*
 * Whether the character set of the current locale (LC_CTYPE) has the
 * Russian letters, so that a terminal in this locale can show the
 * game's text.  It has them if
 * - wctomb() turns the small letter a, U+0430, into bytes that mbtowc()
 *   turns back into U+0430, or
 * - koi8_codeset_has_cyrillic() knows the name of the character set.
 *
 * The first test is enough where wchar_t is Unicode in every locale, as
 * in glibc.  On macOS it is Unicode only in the UTF-8 locales: in the
 * single-byte ones (KOI8-R, CP1251, ISO8859-5 ...) a wchar_t is the
 * byte itself, so wctomb() fails for U+0430, and only the name of the
 * character set tells.  The other way round, for the UTF-8 locales of
 * macOS without a character set in their names ("ru_RU", "en_US")
 * nl_langinfo(CODESET) is "", and only wctomb() tells.  In some of the
 * multibyte locales of macOS (SJIS, GBK, Big5) wctomb() does not fail
 * but writes other bytes; the way back through mbtowc() rules them out.
 */
extern bool koi8_locale_has_cyrillic(void);


/**** The characters of the terminal ****/

/*
 * The curses front-end (main-gcu.c) shows the game's text through the
 * wide-character functions of curses: every KOI8-R byte becomes one
 * wchar_t of the locale, which curses writes in the character set of
 * the terminal.  koi8_locale_wchars() makes the table for that.
 */

/*
 * The number of entries of a table of koi8_locale_wchars(): one for
 * every byte
 */
#define KOI8_WCHARS	256

/*
 * A similar ASCII character, 0x20-0x7E, to show the KOI8-R byte c in its
 * place on a terminal that cannot show c itself.  It takes one cell, as
 * c does, so the screen keeps its layout.
 *   0x20-0x7E (printable ASCII): c itself;
 *   0x00-0x1F, 0x7F (control characters): '?';
 *   box drawing: '-' for the horizontal lines, '|' for the vertical
 *     ones, '=' for the double horizontal line, '+' for the corners,
 *     the tees and the crosses;
 *   blocks and shades (the upper, lower, left, right half, full block,
 *     light, medium and dark shade) and the black square: '#';
 *   the top and bottom halves of the integral: '|';
 *   bullet operator and middle dot: '.';  square root: 'v';
 *   almost equal to: '~';  less-than or equal: '<';
 *   greater-than or equal: '>';  no-break space: ' ';
 *   degree: 'o';  superscript two: '2';  division sign: '/';
 *   copyright sign: 'c';
 *   the Russian letters, io and IO: '?'.
 */
extern byte koi8_to_ascii(byte c);

/*
 * Whether wchar_t is Unicode in the current locale (LC_CTYPE), that is
 * whether the wide character of a character is its Unicode code point.
 *
 * It is in glibc, in every locale, and on macOS in the UTF-8 locales.
 * In the single-byte locales of macOS (KOI8-R, CP1251, ISO8859-5 ...)
 * a wchar_t is the byte of the character set itself: the small letter
 * a is 0xC1 in KOI8-R, 0xE0 in CP1251, not U+0430.
 *
 * TRUE if wctomb() turns U+0430 into bytes that mbtowc() turns back into
 * U+0430.  Otherwise the answer comes from iconv(3): the first character
 * of KOI8-R (from 0xFF down to 0x80) that iconv converts to the character
 * set of the locale, nl_langinfo(CODESET), and back to the same
 * character, tells: TRUE if mbtowc() of its bytes gives its code point.
 * TRUE also if there is no such character (the C locale): then the
 * terminal has none of these characters anyway.
 */
extern bool koi8_locale_wchar_is_unicode(void);

/*
 * Fill table[0] to table[KOI8_WCHARS - 1] with the wide characters, in
 * the current locale (LC_CTYPE), that show the KOI8-R bytes 0-255 on the
 * terminal, one cell each.  Return how many of the bytes 0x80-0xFF got
 * an ASCII character in place of their own.
 *
 * - The printable ASCII characters 0x20-0x7E are themselves.
 * - The control characters 0x00-0x1F and 0x7F are '?'.
 * - For the bytes 0x80-0xFF: if wchar_t is Unicode
 *   (koi8_locale_wchar_is_unicode()), the wide character is the code
 *   point of the byte (koi8_to_ucs()), if wctomb() can write it in the
 *   character set of the locale.  If wchar_t is not Unicode, iconv(3)
 *   converts the character from UTF-8 to that character set
 *   (nl_langinfo(CODESET)); it must convert back to the same character
 *   (libiconv on macOS quietly puts '-' in place of a box drawing line
 *   that CP1251 does not have, and says that all went well), and
 *   mbtowc() must make one wide character of all its bytes, which
 *   wctomb() turns back into the same bytes.
 * - That wide character must be printable (iswprint()) and take one
 *   cell (wcwidth()).  The KOI8-R locale of macOS, for example, has the
 *   bytes of the box drawing characters but takes them for control
 *   characters.
 * - Any byte that does not get its own character so is shown as
 *   koi8_to_ascii() of it.
 *
 * So in a UTF-8 locale, and in the KOI8-R locale of glibc, every byte
 * 0x80-0xFF is its own character; in the KOI8-R locale of macOS the
 * letters are, and the box drawing characters are ASCII.
 */
extern int koi8_locale_wchars(wchar_t *table);

/*
 * The KOI8-R byte (0-255) of the wide character w, which a keyboard in
 * the current locale gave, by the table that koi8_locale_wchars() has
 * made: w itself for 0-0x7F (ASCII, the control characters among them),
 * the byte of the table whose own character w is for other characters,
 * and -1 for a character that is in no entry, or that is only the ASCII
 * replacement of some byte.  So for every byte c of 0x80-0xFF that has
 * its own character in the table, koi8_from_locale_wchar(table,
 * table[c]) is c.
 */
extern int koi8_from_locale_wchar(const wchar_t *table, wchar_t w);


/**** Messages to the terminal ****/

/*
 * fputs(s, fp) in the character set of the current locale (LC_CTYPE),
 * that of the terminal: s is the game's text in KOI8-R, and fp is a
 * stream that goes to the terminal, as stderr does with the messages of
 * plog() and quit() (z-util.c).  It writes in the locale, not in UTF-8,
 * so that a KOI8-R terminal shows the message too.
 *
 * - ASCII, 0x00-0x7F, is written as it is, the newlines and the tabs
 *   among it.
 * - Every other byte is written as the bytes (wctomb()) of its wide
 *   character in the table of koi8_locale_wchars(): its own character,
 *   if the character set has it and it is printable, or else its ASCII
 *   replacement, koi8_to_ascii().  So in a UTF-8 locale the message is
 *   UTF-8, in a KOI8-R one KOI8-R, in a CP1251 one CP1251; in a locale
 *   without Russian letters (C, POSIX) every letter is '?', and the
 *   rest of the message, the ASCII text and the numbers, is still read.
 *   This works in any locale: it is the C locale if setlocale() has not
 *   been called yet.
 *
 * The table is made anew for every call (messages are few), on the
 * stack: nothing is got with malloc() here, so this may report that
 * there is no memory.  (Where wchar_t is not Unicode, the table needs
 * iconv_open(); if that fails, the letters are written as '?'.)
 * Return a non-negative value, or EOF if writing failed.
 */
extern int koi8_locale_fputs(cptr s, FILE *fp);


/**** Text from the command line ****/

/*
 * Convert the string src, in the character set of the current locale
 * (LC_CTYPE), to KOI8-R in dst, which has room for size bytes, and
 * return the length of the whole result (without the final '\0').  The
 * arguments of the command line come so, from the terminal: the name of
 * the character of "-u<name>", for one.  This is the way back of
 * koi8_locale_fputs().
 *
 * - mbrtowc() reads the characters of src.  ASCII is itself.
 * - Where wchar_t is Unicode (koi8_locale_wchar_is_unicode()), any other
 *   character is converted as by ucs_to_koi8_fallback(): a character
 *   that KOI8-R does not have is replaced by a similar ASCII character
 *   or '?'.
 * - Where it is not (the single-byte locales of macOS), the character
 *   is the byte whose own character it is in the table of
 *   koi8_locale_wchars(), as by koi8_from_locale_wchar(), or else '?'.
 * - Bytes that are not a character of the locale give '?', one for each
 *   byte.  In a locale without the Russian letters no letter comes out:
 *   in the C locale of glibc every byte 0x80-0xFF gives '?', in that of
 *   macOS it is a character of Latin-1, which gives '?' or a sign.
 * - Every character gives one byte, so the result never takes more
 *   bytes than src.  At most size - 1 bytes of the result are written,
 *   and then '\0', so the result is always terminated and never ends in
 *   the middle of a character of src.  If the return value is size or
 *   more, the result was cut.  If size is 0, nothing is written, and dst
 *   may be NULL.  dst and src must not overlap.
 */
extern size_t koi8_from_locale(char *dst, size_t size, cptr src);


#endif /* INCLUDED_Z_KOI8_H */
