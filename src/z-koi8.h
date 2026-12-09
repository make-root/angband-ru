/* File: z-koi8.h */

/*
 * KOI8-R and Unicode: the tables, conversion of strings between KOI8-R
 * and UTF-8, and the character classes and case of KOI8-R.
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
 * This module needs nothing from the game but "h-basic.h".
 */

#ifndef INCLUDED_Z_KOI8_H
#define INCLUDED_Z_KOI8_H

#include "h-basic.h"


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


#endif /* INCLUDED_Z_KOI8_H */
