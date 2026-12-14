/* File: z-koi8.c */

/*
 * Purpose: KOI8-R and Unicode -- the tables, conversion of strings
 * between KOI8-R and UTF-8, the lines of the text files, writing text
 * files in UTF-8, the character classes and case of KOI8-R, whether the
 * character set of the locale has the Russian letters, the wide
 * characters that show KOI8-R text on the terminal, and messages to the
 * terminal and text from the command line in the character set of the
 * locale.  See "z-koi8.h".
 *
 * Written for the UTF-8 version of the Russian translation.  It may be
 * copied and distributed on the same terms as the rest of the game.
 */

/*
 * wcwidth() is X/Open: glibc declares it only with _XOPEN_SOURCE or
 * _GNU_SOURCE (macOS always does).  _GNU_SOURCE gives everything else
 * too, so it changes nothing that this file uses.
 */
#ifndef _GNU_SOURCE
# define _GNU_SOURCE
#endif

#include "z-koi8.h"

#include <langinfo.h>
#include <limits.h>
#include <wchar.h>
#include <wctype.h>
#include <iconv.h>


/*
 * The Unicode code points of the KOI8-R bytes 0x80-0xFF (RFC 1489).
 * The bytes 0x00-0x7F are ASCII.
 */
static const u16b koi8_high_ucs[128] =
{
	0x2500, 0x2502, 0x250C, 0x2510, 0x2514, 0x2518, 0x251C, 0x2524,	/* 80-87 */
	0x252C, 0x2534, 0x253C, 0x2580, 0x2584, 0x2588, 0x258C, 0x2590,	/* 88-8F */
	0x2591, 0x2592, 0x2593, 0x2320, 0x25A0, 0x2219, 0x221A, 0x2248,	/* 90-97 */
	0x2264, 0x2265, 0x00A0, 0x2321, 0x00B0, 0x00B2, 0x00B7, 0x00F7,	/* 98-9F */
	0x2550, 0x2551, 0x2552, 0x0451, 0x2553, 0x2554, 0x2555, 0x2556,	/* A0-A7 */
	0x2557, 0x2558, 0x2559, 0x255A, 0x255B, 0x255C, 0x255D, 0x255E,	/* A8-AF */
	0x255F, 0x2560, 0x2561, 0x0401, 0x2562, 0x2563, 0x2564, 0x2565,	/* B0-B7 */
	0x2566, 0x2567, 0x2568, 0x2569, 0x256A, 0x256B, 0x256C, 0x00A9,	/* B8-BF */
	0x044E, 0x0430, 0x0431, 0x0446, 0x0434, 0x0435, 0x0444, 0x0433,	/* C0-C7 */
	0x0445, 0x0438, 0x0439, 0x043A, 0x043B, 0x043C, 0x043D, 0x043E,	/* C8-CF */
	0x043F, 0x044F, 0x0440, 0x0441, 0x0442, 0x0443, 0x0436, 0x0432,	/* D0-D7 */
	0x044C, 0x044B, 0x0437, 0x0448, 0x044D, 0x0449, 0x0447, 0x044A,	/* D8-DF */
	0x042E, 0x0410, 0x0411, 0x0426, 0x0414, 0x0415, 0x0424, 0x0413,	/* E0-E7 */
	0x0425, 0x0418, 0x0419, 0x041A, 0x041B, 0x041C, 0x041D, 0x041E,	/* E8-EF */
	0x041F, 0x042F, 0x0420, 0x0421, 0x0422, 0x0423, 0x0416, 0x0412,	/* F0-F7 */
	0x042C, 0x042B, 0x0417, 0x0428, 0x042D, 0x0429, 0x0427, 0x042A	/* F8-FF */
};


/*
 * The same 128 characters sorted by code point, for the binary search
 * of ucs_to_koi8().
 */
typedef struct ucs_koi8_pair ucs_koi8_pair;

struct ucs_koi8_pair
{
	u16b ucs;
	byte koi8;
};

#define UCS_KOI8_N	128

static const ucs_koi8_pair ucs_koi8_high[UCS_KOI8_N] =
{
	{ 0x00A0, 0x9A }, { 0x00A9, 0xBF }, { 0x00B0, 0x9C }, { 0x00B2, 0x9D },
	{ 0x00B7, 0x9E }, { 0x00F7, 0x9F }, { 0x0401, 0xB3 }, { 0x0410, 0xE1 },
	{ 0x0411, 0xE2 }, { 0x0412, 0xF7 }, { 0x0413, 0xE7 }, { 0x0414, 0xE4 },
	{ 0x0415, 0xE5 }, { 0x0416, 0xF6 }, { 0x0417, 0xFA }, { 0x0418, 0xE9 },
	{ 0x0419, 0xEA }, { 0x041A, 0xEB }, { 0x041B, 0xEC }, { 0x041C, 0xED },
	{ 0x041D, 0xEE }, { 0x041E, 0xEF }, { 0x041F, 0xF0 }, { 0x0420, 0xF2 },
	{ 0x0421, 0xF3 }, { 0x0422, 0xF4 }, { 0x0423, 0xF5 }, { 0x0424, 0xE6 },
	{ 0x0425, 0xE8 }, { 0x0426, 0xE3 }, { 0x0427, 0xFE }, { 0x0428, 0xFB },
	{ 0x0429, 0xFD }, { 0x042A, 0xFF }, { 0x042B, 0xF9 }, { 0x042C, 0xF8 },
	{ 0x042D, 0xFC }, { 0x042E, 0xE0 }, { 0x042F, 0xF1 }, { 0x0430, 0xC1 },
	{ 0x0431, 0xC2 }, { 0x0432, 0xD7 }, { 0x0433, 0xC7 }, { 0x0434, 0xC4 },
	{ 0x0435, 0xC5 }, { 0x0436, 0xD6 }, { 0x0437, 0xDA }, { 0x0438, 0xC9 },
	{ 0x0439, 0xCA }, { 0x043A, 0xCB }, { 0x043B, 0xCC }, { 0x043C, 0xCD },
	{ 0x043D, 0xCE }, { 0x043E, 0xCF }, { 0x043F, 0xD0 }, { 0x0440, 0xD2 },
	{ 0x0441, 0xD3 }, { 0x0442, 0xD4 }, { 0x0443, 0xD5 }, { 0x0444, 0xC6 },
	{ 0x0445, 0xC8 }, { 0x0446, 0xC3 }, { 0x0447, 0xDE }, { 0x0448, 0xDB },
	{ 0x0449, 0xDD }, { 0x044A, 0xDF }, { 0x044B, 0xD9 }, { 0x044C, 0xD8 },
	{ 0x044D, 0xDC }, { 0x044E, 0xC0 }, { 0x044F, 0xD1 }, { 0x0451, 0xA3 },
	{ 0x2219, 0x95 }, { 0x221A, 0x96 }, { 0x2248, 0x97 }, { 0x2264, 0x98 },
	{ 0x2265, 0x99 }, { 0x2320, 0x93 }, { 0x2321, 0x9B }, { 0x2500, 0x80 },
	{ 0x2502, 0x81 }, { 0x250C, 0x82 }, { 0x2510, 0x83 }, { 0x2514, 0x84 },
	{ 0x2518, 0x85 }, { 0x251C, 0x86 }, { 0x2524, 0x87 }, { 0x252C, 0x88 },
	{ 0x2534, 0x89 }, { 0x253C, 0x8A }, { 0x2550, 0xA0 }, { 0x2551, 0xA1 },
	{ 0x2552, 0xA2 }, { 0x2553, 0xA4 }, { 0x2554, 0xA5 }, { 0x2555, 0xA6 },
	{ 0x2556, 0xA7 }, { 0x2557, 0xA8 }, { 0x2558, 0xA9 }, { 0x2559, 0xAA },
	{ 0x255A, 0xAB }, { 0x255B, 0xAC }, { 0x255C, 0xAD }, { 0x255D, 0xAE },
	{ 0x255E, 0xAF }, { 0x255F, 0xB0 }, { 0x2560, 0xB1 }, { 0x2561, 0xB2 },
	{ 0x2562, 0xB4 }, { 0x2563, 0xB5 }, { 0x2564, 0xB6 }, { 0x2565, 0xB7 },
	{ 0x2566, 0xB8 }, { 0x2567, 0xB9 }, { 0x2568, 0xBA }, { 0x2569, 0xBB },
	{ 0x256A, 0xBC }, { 0x256B, 0xBD }, { 0x256C, 0xBE }, { 0x2580, 0x8B },
	{ 0x2584, 0x8C }, { 0x2588, 0x8D }, { 0x258C, 0x8E }, { 0x2590, 0x8F },
	{ 0x2591, 0x90 }, { 0x2592, 0x91 }, { 0x2593, 0x92 }, { 0x25A0, 0x94 }
};


/*
 * What utf8_decode() returns for bytes that are not valid UTF-8.  It is
 * not a code point, so ucs_to_koi8_fallback() makes it '?'.
 */
#define UCS_INVALID	0xFFFFFFFFUL


/*
 * The Unicode code point of a KOI8-R byte
 */
u32b koi8_to_ucs(byte c)
{
	/* ASCII */
	if (c < 0x80) return (c);

	return (koi8_high_ucs[c - 0x80]);
}


/*
 * The KOI8-R byte of a Unicode code point, or -1
 */
int ucs_to_koi8(u32b u)
{
	int lo = 0;
	int hi = UCS_KOI8_N - 1;

	/* ASCII */
	if (u < 0x80) return ((int)u);

	/* Binary search */
	while (lo <= hi)
	{
		int mid = (lo + hi) / 2;

		if (u < ucs_koi8_high[mid].ucs) hi = mid - 1;
		else if (u > ucs_koi8_high[mid].ucs) lo = mid + 1;
		else return (ucs_koi8_high[mid].koi8);
	}

	/* Not in KOI8-R */
	return (-1);
}


/*
 * The KOI8-R byte of a Unicode code point, or a similar character
 */
byte ucs_to_koi8_fallback(u32b u)
{
	int c = ucs_to_koi8(u);

	/* In KOI8-R */
	if (c >= 0) return ((byte)c);

	switch (u)
	{
		/* Double quotation marks */
		case 0x00AB:
		case 0x00BB:
		case 0x201E:
		case 0x201C:
		case 0x201D:
			return ('"');

		/* Single quotation marks */
		case 0x2018:
		case 0x2019:
			return ('\'');

		/* Em dash, en dash */
		case 0x2014:
		case 0x2013:
			return ('-');

		/* Numero sign */
		case 0x2116:
			return ('N');
	}

	/* Anything else */
	return ('?');
}


/*
 * Decode the UTF-8 character at *sp, and advance *sp past it.
 *
 * Return its code point, or UCS_INVALID for bytes that are not valid
 * UTF-8.  Then *sp is advanced past one "maximal subpart" (the longest
 * start of a valid sequence, or else one byte), so the next call starts
 * at the first byte that does not fit.  It may be the final '\0'.
 *
 * The valid sequences are those of table 3-7 of the Unicode standard:
 * the range of the second byte depends on the first one, which rules
 * out overlong forms, surrogates and code points above U+10FFFF.
 */
static u32b utf8_decode(const byte **sp)
{
	const byte *s = *sp;
	u32b u = *s++;
	byte lo = 0x80, hi = 0xBF;
	int n;

	/* ASCII */
	if (u < 0x80)
	{
		*sp = s;
		return (u);
	}

	/*
	 * The first byte: how many bytes follow, the bits of the code point,
	 * the range of the second byte
	 */
	if ((u >= 0xC2) && (u <= 0xDF))
	{
		n = 1;
		u &= 0x1F;
	}
	else if ((u >= 0xE0) && (u <= 0xEF))
	{
		n = 2;
		if (u == 0xE0) lo = 0xA0;
		if (u == 0xED) hi = 0x9F;
		u &= 0x0F;
	}
	else if ((u >= 0xF0) && (u <= 0xF4))
	{
		n = 3;
		if (u == 0xF0) lo = 0x90;
		if (u == 0xF4) hi = 0x8F;
		u &= 0x07;
	}
	else
	{
		/* 0x80-0xC1, 0xF5-0xFF never start a character */
		*sp = s;
		return (UCS_INVALID);
	}

	/* The continuation bytes */
	while (n--)
	{
		/* Cut short: the bytes so far are one invalid character */
		if ((*s < lo) || (*s > hi))
		{
			*sp = s;
			return (UCS_INVALID);
		}

		u = (u << 6) | (*s++ & 0x3F);

		/* The other bytes may be any continuation byte */
		lo = 0x80;
		hi = 0xBF;
	}

	*sp = s;
	return (u);
}


/*
 * Encode the code point u, below U+10000, in UTF-8 into buf.  Return the
 * number of bytes (1-3).  All the characters of KOI8-R are below
 * U+10000.
 */
static size_t utf8_encode(byte *buf, u32b u)
{
	if (u < 0x80)
	{
		buf[0] = (byte)u;
		return (1);
	}

	if (u < 0x800)
	{
		buf[0] = (byte)(0xC0 | (u >> 6));
		buf[1] = (byte)(0x80 | (u & 0x3F));
		return (2);
	}

	buf[0] = (byte)(0xE0 | (u >> 12));
	buf[1] = (byte)(0x80 | ((u >> 6) & 0x3F));
	buf[2] = (byte)(0x80 | (u & 0x3F));
	return (3);
}


/*
 * Convert a UTF-8 string to KOI8-R
 */
size_t koi8_from_utf8(char *dst, size_t size, cptr src)
{
	const byte *s = (const byte *)src;
	size_t len = 0;

	/*
	 * Every character gives one byte, and it takes at least one byte of
	 * the text, so in place the result never overtakes the text.
	 */
	while (*s)
	{
		byte c = ucs_to_koi8_fallback(utf8_decode(&s));

		/* Leave room for the final '\0' */
		if (len + 1 < size) dst[len] = (char)c;

		len++;
	}

	/* Terminate */
	if (size) dst[(len < size) ? len : size - 1] = '\0';

	return (len);
}


/*
 * Convert a KOI8-R string to UTF-8
 */
size_t koi8_to_utf8(char *dst, size_t size, cptr src)
{
	const byte *s = (const byte *)src;
	size_t len = 0;
	size_t used = 0;
	bool cut = FALSE;

	for (; *s; s++)
	{
		byte buf[KOI8_UTF8_MAX];
		size_t n = utf8_encode(buf, koi8_to_ucs(*s));

		/* The whole character and the final '\0' fit */
		if (!cut && (used + n < size))
		{
			memcpy(dst + used, buf, n);
			used += n;
		}

		/* Write nothing more */
		else
		{
			cut = TRUE;
		}

		len += n;
	}

	/* Terminate */
	if (size) dst[used] = '\0';

	return (len);
}


/*
 * Make a line of a text file in UTF-8 into a line of KOI8-R text.  See
 * "z-koi8.h".
 *
 * After the conversion of a character this is the loop of the old
 * my_fgets() of util.c, which read KOI8-R files: the same tab stops, the
 * same characters dropped, the same limit.
 */
errr koi8_line_from_utf8(char *dst, size_t size, cptr src)
{
	const byte *s = (const byte *)src;
	size_t len = 0;
	size_t max;

	/* Paranoia */
	if (!size) return (1);

	/* Leave a byte for the final '\0' */
	max = size - 1;

	/* Skip a byte order mark */
	if ((s[0] == 0xEF) && (s[1] == 0xBB) && (s[2] == 0xBF)) s += 3;

	/* While there is room left in dst */
	while (len < max)
	{
		byte c;

		/* End of the line */
		if (!*s)
		{
			/* Terminate */
			dst[len] = '\0';

			/* Success */
			return (0);
		}

		/* The next character, in KOI8-R */
		c = ucs_to_koi8_fallback(utf8_decode(&s));

		/* Expand a tab into spaces */
		if (c == '\t')
		{
			/* Next tab stop */
			size_t tabstop = ((len + KOI8_TAB_COLUMNS) / KOI8_TAB_COLUMNS) *
			                 KOI8_TAB_COLUMNS;

			/* Bounds check */
			if (tabstop >= max) break;

			/* Convert it to spaces */
			while (len < tabstop) dst[len++] = ' ';
		}

		/* Ignore non-printables */
		else if (koi8_isprint(c))
		{
			/* Store the character */
			dst[len++] = (char)c;
		}
	}

	/* Too long: an empty string */
	dst[0] = '\0';

	/* Error */
	return (1);
}


/*
 * Writing text files.  See "z-koi8.h".
 */

/*
 * text_write() converts at most this many bytes of KOI8-R at a time, into
 * a buffer that always has room for them
 */
#define TEXT_PIECE	256

/*
 * text_vfprintf() makes the result in a buffer of this size, or else in
 * memory got for it
 */
#define TEXT_FORMAT_SIZE	1024


/*
 * Write the n bytes of KOI8-R text at s to fp in UTF-8, and add the number
 * of bytes written to *total.  Return 0, or -1 if writing failed.
 *
 * A '\0' among the bytes is written as it is (fprintf() writes one for
 * "%c" of 0): it is the same in UTF-8, but would end the string for
 * koi8_to_utf8().
 */
static int text_write(FILE *fp, cptr s, size_t n, size_t *total)
{
	char piece[TEXT_PIECE + 1];
	char utf8[TEXT_PIECE * KOI8_UTF8_MAX + 1];

	while (n)
	{
		size_t len = 0;
		size_t ulen;

		/* A '\0' */
		if (!*s)
		{
			if (putc('\0', fp) == EOF) return (-1);

			(*total)++;
			s++;
			n--;
			continue;
		}

		/* The next piece, up to a '\0' */
		while ((len < n) && (len < TEXT_PIECE) && s[len])
		{
			piece[len] = s[len];
			len++;
		}
		piece[len] = '\0';

		/* Convert it, all of it, and write it */
		ulen = koi8_to_utf8(utf8, sizeof(utf8), piece);
		if (fwrite(utf8, 1, ulen, fp) != ulen) return (-1);

		*total += ulen;
		s += len;
		n -= len;
	}

	/* Success */
	return (0);
}


/*
 * fprintf() in UTF-8, with a va_list
 */
int text_vfprintf(FILE *fp, cptr fmt, va_list vp)
{
	char buf[TEXT_FORMAT_SIZE];
	char *text = buf;
	size_t total = 0;
	va_list again;
	int n;
	int err;

	/* The arguments once more, for a result that does not fit in buf */
	va_copy(again, vp);

	/* The result in KOI8-R */
	n = vsnprintf(buf, sizeof(buf), fmt, vp);

	/* Too long for buf: make it again in memory of its size */
	if ((n >= 0) && ((size_t)n >= sizeof(buf)))
	{
		text = malloc((size_t)n + 1);

		/* No memory, or (paranoia) another result */
		if (!text || (vsnprintf(text, (size_t)n + 1, fmt, again) != n))
		{
			n = -1;
		}
	}

	va_end(again);

	/* Write nothing on an error */
	if (n < 0)
	{
		if (text != buf) free(text);
		return (-1);
	}

	/* Write it in UTF-8 */
	err = text_write(fp, text, (size_t)n, &total);

	if (text != buf) free(text);

	/* Writing failed, or the number does not fit in the result */
	if (err || (total > INT_MAX)) return (-1);

	return ((int)total);
}


/*
 * fprintf() in UTF-8
 */
int text_fprintf(FILE *fp, cptr fmt, ...)
{
	va_list vp;
	int n;

	va_start(vp, fmt);
	n = text_vfprintf(fp, fmt, vp);
	va_end(vp);

	return (n);
}


/*
 * fputs() in UTF-8
 */
int text_fputs(cptr s, FILE *fp)
{
	size_t total = 0;

	if (text_write(fp, s, strlen(s), &total)) return (EOF);

	return (0);
}


/*
 * fputc() in UTF-8
 */
int text_fputc(int c, FILE *fp)
{
	char s[1];
	size_t total = 0;

	s[0] = (char)(byte)c;

	if (text_write(fp, s, 1, &total)) return (EOF);

	return ((byte)c);
}


/*
 * Character classes and case.  See "z-koi8.h".
 */

bool koi8_isupper(int c)
{
	c &= 0xFF;

	return (((c >= 'A') && (c <= 'Z')) || (c >= 0xE0) || (c == 0xB3));
}

bool koi8_islower(int c)
{
	c &= 0xFF;

	return (((c >= 'a') && (c <= 'z')) ||
	        ((c >= 0xC0) && (c <= 0xDF)) || (c == 0xA3));
}

bool koi8_isalpha(int c)
{
	return (koi8_isupper(c) || koi8_islower(c));
}

bool koi8_isprint(int c)
{
	c &= 0xFF;

	return (((c >= 0x20) && (c <= 0x7E)) || (c >= 0x80));
}

int koi8_toupper(int c)
{
	c &= 0xFF;

	if ((c >= 'a') && (c <= 'z')) return (c - 'a' + 'A');
	if ((c >= 0xC0) && (c <= 0xDF)) return (c + 0x20);
	if (c == 0xA3) return (0xB3);

	return (c);
}

int koi8_tolower(int c)
{
	c &= 0xFF;

	if ((c >= 'A') && (c <= 'Z')) return (c - 'A' + 'a');
	if (c >= 0xE0) return (c - 0x20);
	if (c == 0xB3) return (0xA3);

	return (c);
}

int koi8_letter_index(int c)
{
	c &= 0xFF;

	/* 0xC0-0xDF and 0xE0-0xFF: the low 5 bits */
	if (c >= 0xC0) return (c & 0x1F);

	return (-1);
}


/*
 * The character sets that have the Russian letters, for
 * koi8_codeset_has_cyrillic(): only the letters, as capital letters, and
 * the digits of their names.
 */
static cptr cyrillic_codesets[] =
{
	"UTF8",
	"KOI8R", "KOI8U",
	"CP1251", "WINDOWS1251",
	"ISO88595",
	"CP866", "IBM866",
	"CP1131",
	"PT154"
};

#define CYRILLIC_CODESETS_N \
	((int)(sizeof(cyrillic_codesets) / sizeof(cyrillic_codesets[0])))


/*
 * Whether the name of a character set is key, a name of capital letters
 * and digits: only the letters and digits of the name count, the case
 * of the letters does not, and a '@' ends the name.
 */
static bool codeset_is(cptr name, cptr key)
{
	for (; *name && (*name != '@'); name++)
	{
		int c = (byte)*name;

		/* A small letter counts as the capital one */
		if ((c >= 'a') && (c <= 'z')) c = c - 'a' + 'A';

		/* Skip '-', '_' and the like */
		if (!(((c >= 'A') && (c <= 'Z')) || ((c >= '0') && (c <= '9'))))
		{
			continue;
		}

		if (c != *key++) return (FALSE);
	}

	return (*key == '\0');
}


/*
 * Whether a character set has the Russian letters, by its name
 */
bool koi8_codeset_has_cyrillic(cptr codeset)
{
	int i;

	if (!codeset) return (FALSE);

	for (i = 0; i < CYRILLIC_CODESETS_N; i++)
	{
		if (codeset_is(codeset, cyrillic_codesets[i])) return (TRUE);
	}

	return (FALSE);
}


/*
 * Whether the character set of the current locale has the Russian
 * letters.  See "z-koi8.h".
 */
bool koi8_locale_has_cyrillic(void)
{
	char buf[MB_LEN_MAX];
	wchar_t wc = 0;
	int n;

	/* The small letter a to bytes, and back */
	(void)wctomb(NULL, 0);
	n = wctomb(buf, (wchar_t)0x0430);
	if (n > 0)
	{
		(void)mbtowc(NULL, NULL, 0);
		if ((mbtowc(&wc, buf, (size_t)n) == n) && (wc == (wchar_t)0x0430))
		{
			return (TRUE);
		}
	}

	/* The name of the character set */
	return (koi8_codeset_has_cyrillic(nl_langinfo(CODESET)));
}


/*
 * The characters of the terminal.  See "z-koi8.h".
 */

/*
 * The ASCII characters of koi8_to_ascii() for the KOI8-R bytes 0x80-0xFF
 */
static const char koi8_high_ascii[128] =
{
	/* 80-87: horizontal, vertical, the corners, the tees */
	'-', '|', '+', '+', '+', '+', '+', '+',
	/* 88-8F: the tees, the cross, the half blocks, the full block */
	'+', '+', '+', '#', '#', '#', '#', '#',
	/* 90-97: three shades, top half integral, black square, bullet
	 * operator, square root, almost equal to */
	'#', '#', '#', '|', '#', '.', 'v', '~',
	/* 98-9F: less-than or equal, greater-than or equal, no-break space,
	 * bottom half integral, degree, superscript two, middle dot,
	 * division sign */
	'<', '>', ' ', '|', 'o', '2', '.', '/',
	/* A0-A7: double horizontal, double vertical, a corner, io, corners */
	'=', '|', '+', '?', '+', '+', '+', '+',
	/* A8-AF: corners, a tee */
	'+', '+', '+', '+', '+', '+', '+', '+',
	/* B0-B7: tees, IO, tees */
	'+', '+', '+', '?', '+', '+', '+', '+',
	/* B8-BF: tees, crosses, copyright sign */
	'+', '+', '+', '+', '+', '+', '+', 'c',
	/* C0-FF: the Russian letters */
	'?', '?', '?', '?', '?', '?', '?', '?',
	'?', '?', '?', '?', '?', '?', '?', '?',
	'?', '?', '?', '?', '?', '?', '?', '?',
	'?', '?', '?', '?', '?', '?', '?', '?',
	'?', '?', '?', '?', '?', '?', '?', '?',
	'?', '?', '?', '?', '?', '?', '?', '?',
	'?', '?', '?', '?', '?', '?', '?', '?',
	'?', '?', '?', '?', '?', '?', '?', '?'
};


/*
 * A similar ASCII character for a KOI8-R byte
 */
byte koi8_to_ascii(byte c)
{
	/* Control characters */
	if ((c < 0x20) || (c == 0x7F)) return ('?');

	/* Printable ASCII */
	if (c < 0x80) return (c);

	return ((byte)koi8_high_ascii[c - 0x80]);
}


/*
 * No conversion, for iconv_t
 */
#define NO_ICONV	((iconv_t)-1)


/*
 * Run the conversion cd over the n bytes at in.  Put the result into
 * out, which has room for size bytes, and return its length, or -1 if
 * iconv() failed, did not convert all of in, or reports a conversion that
 * is not reversible.
 */
static int run_iconv(iconv_t cd, cptr in, size_t n, char *out, size_t size)
{
	char buf[16];
	char *inp = buf;
	char *outp = out;
	size_t inleft = n;
	size_t outleft = size;

	/* Paranoia */
	if (n > sizeof(buf)) return (-1);

	/* iconv() takes "char **" on some systems, "const char **" on others */
	memcpy(buf, in, n);

	/* The initial state */
	(void)iconv(cd, NULL, NULL, NULL, NULL);

	if (iconv(cd, &inp, &inleft, &outp, &outleft) != 0) return (-1);

	/* Back to the initial state, for a character set with states */
	if (iconv(cd, NULL, NULL, &outp, &outleft) == (size_t)-1) return (-1);

	if (inleft) return (-1);

	return ((int)(outp - out));
}


/*
 * Convert the character u to the character set of the locale with iconv:
 * from UTF-8 with to, and back to the same UTF-8 with back.  Put its
 * bytes into buf, which has room for size bytes, and return their
 * number, or -1 if the character set does not have u.
 *
 * libiconv on macOS quietly puts a similar character in place of one
 * that the character set does not have (U+2500 becomes '-' in CP1251)
 * and reports success; the way back finds that out.
 */
static int ucs_to_locale_bytes(iconv_t to, iconv_t back, u32b u,
                               char *buf, size_t size)
{
	byte utf8[KOI8_UTF8_MAX];
	char again[16];
	size_t len;
	int n, m;

	/* No conversion */
	if ((to == NO_ICONV) || (back == NO_ICONV)) return (-1);

	/* All the characters of KOI8-R are below U+10000 */
	if (u >= 0x10000) return (-1);

	len = utf8_encode(utf8, u);

	n = run_iconv(to, (cptr)utf8, len, buf, size);
	if (n <= 0) return (-1);

	m = run_iconv(back, buf, (size_t)n, again, sizeof(again));
	if ((m != (int)len) || memcmp(again, utf8, len)) return (-1);

	return (n);
}


/*
 * Open the conversions from UTF-8 to the character set of the locale
 * (*to) and back (*back).  Either is NO_ICONV if iconv does not know the
 * character set.
 */
static void open_locale_iconv(iconv_t *to, iconv_t *back)
{
	cptr codeset = nl_langinfo(CODESET);

	*to = *back = NO_ICONV;

	if (!codeset || !*codeset) return;

	*to = iconv_open(codeset, "UTF-8");
	*back = iconv_open("UTF-8", codeset);
}


/*
 * Close the conversions of open_locale_iconv()
 */
static void close_locale_iconv(iconv_t to, iconv_t back)
{
	if (to != NO_ICONV) (void)iconv_close(to);
	if (back != NO_ICONV) (void)iconv_close(back);
}


/*
 * Whether mbtowc() makes one wide character of all the n bytes at buf;
 * put it into *wc
 */
static bool bytes_to_wchar(cptr buf, int n, wchar_t *wc)
{
	if (n <= 0) return (FALSE);

	(void)mbtowc(NULL, NULL, 0);
	return (mbtowc(wc, buf, (size_t)n) == n);
}


/*
 * Whether wctomb() writes the wide character wc as bytes; put them into
 * buf, which has room for MB_LEN_MAX bytes, and their number into *n
 */
static bool wchar_to_bytes(wchar_t wc, char *buf, int *n)
{
	(void)wctomb(NULL, 0);
	*n = wctomb(buf, wc);

	return (*n > 0);
}


/*
 * Whether wchar_t is Unicode in the current locale
 */
bool koi8_locale_wchar_is_unicode(void)
{
	char buf[MB_LEN_MAX];
	iconv_t to, back;
	wchar_t wc;
	bool unicode = TRUE;
	int n, c;

	/* The small letter a to bytes, and back */
	if (wchar_to_bytes((wchar_t)0x0430, buf, &n) &&
	    bytes_to_wchar(buf, n, &wc) && (wc == (wchar_t)0x0430))
	{
		return (TRUE);
	}

	/* The first character of KOI8-R that iconv converts tells */
	open_locale_iconv(&to, &back);

	for (c = 0xFF; c >= 0x80; c--)
	{
		u32b u = koi8_to_ucs((byte)c);

		n = ucs_to_locale_bytes(to, back, u, buf, sizeof(buf));
		if (n <= 0) continue;

		unicode = (bytes_to_wchar(buf, n, &wc) && (wc == (wchar_t)u));
		break;
	}

	close_locale_iconv(to, back);

	return (unicode);
}


/*
 * Find the wide character of the locale for the code point u: in *wc,
 * if the locale can write it and it is printable and one cell wide.
 * unicode is koi8_locale_wchar_is_unicode(); to and back are the
 * conversions of open_locale_iconv(), used if it is FALSE.
 */
static bool locale_wchar(u32b u, bool unicode, iconv_t to, iconv_t back,
                         wchar_t *wc)
{
	char buf[MB_LEN_MAX];
	char again[MB_LEN_MAX];
	int n, m;

	if (unicode)
	{
		/* The code point, if the locale writes it and reads it back */
		wchar_t check;

		*wc = (wchar_t)u;
		if (!wchar_to_bytes(*wc, buf, &n)) return (FALSE);
		if (!bytes_to_wchar(buf, n, &check) || (check != *wc)) return (FALSE);
	}
	else
	{
		/* The bytes of the character set, and their wide character */
		n = ucs_to_locale_bytes(to, back, u, buf, sizeof(buf));
		if (!bytes_to_wchar(buf, n, wc)) return (FALSE);

		/* It must give the same bytes */
		if (!wchar_to_bytes(*wc, again, &m)) return (FALSE);
		if ((m != n) || memcmp(again, buf, (size_t)n)) return (FALSE);
	}

	/* One printable cell */
	return (iswprint((wint_t)*wc) && (wcwidth(*wc) == 1));
}


/*
 * The wide characters of the KOI8-R bytes in the current locale
 */
int koi8_locale_wchars(wchar_t *table)
{
	bool unicode = koi8_locale_wchar_is_unicode();
	iconv_t to = NO_ICONV, back = NO_ICONV;
	int replaced = 0;
	int c;

	/* The conversions, where wchar_t is not Unicode */
	if (!unicode) open_locale_iconv(&to, &back);

	for (c = 0; c < KOI8_WCHARS; c++)
	{
		wchar_t wc;

		/* Printable ASCII */
		if ((c >= 0x20) && (c < 0x7F))
		{
			table[c] = (wchar_t)c;
		}

		/* The character itself */
		else if ((c >= 0x80) &&
		         locale_wchar(koi8_to_ucs((byte)c), unicode, to, back, &wc))
		{
			table[c] = wc;
		}

		/* Control characters, and what the terminal cannot show */
		else
		{
			table[c] = (wchar_t)koi8_to_ascii((byte)c);
			if (c >= 0x80) replaced++;
		}
	}

	close_locale_iconv(to, back);

	return (replaced);
}


/*
 * The KOI8-R byte of a wide character of the locale
 */
int koi8_from_locale_wchar(const wchar_t *table, wchar_t w)
{
	int c;

	/* ASCII (wchar_t may be signed or not) */
	if ((unsigned long)w < 0x80) return ((int)w);

	/*
	 * The bytes 0x80-0xFF.  An ASCII replacement in the table is below
	 * 0x80, so it never matches here.
	 */
	for (c = 0x80; c < KOI8_WCHARS; c++)
	{
		if (table[c] == w) return (c);
	}

	/* Not a character of KOI8-R */
	return (-1);
}


/*
 * fputs() in the character set of the locale
 */
int koi8_locale_fputs(cptr s, FILE *fp)
{
	wchar_t table[KOI8_WCHARS];
	const byte *p = (const byte *)s;

	/* The wide characters of the bytes in the locale */
	(void)koi8_locale_wchars(table);

	for (; *p; p++)
	{
		char buf[MB_LEN_MAX];
		int n;

		/* ASCII as it is */
		if (*p < 0x80)
		{
			if (putc(*p, fp) == EOF) return (EOF);
			continue;
		}

		/* The bytes of its wide character (paranoia: or its replacement) */
		if (!wchar_to_bytes(table[*p], buf, &n))
		{
			buf[0] = (char)koi8_to_ascii(*p);
			n = 1;
		}

		if (fwrite(buf, 1, (size_t)n, fp) != (size_t)n) return (EOF);
	}

	return (0);
}


/*
 * Convert a string in the character set of the locale to KOI8-R
 */
size_t koi8_from_locale(char *dst, size_t size, cptr src)
{
	wchar_t table[KOI8_WCHARS];
	bool unicode = koi8_locale_wchar_is_unicode();
	mbstate_t state;
	size_t left = strlen(src);
	size_t len = 0;

	/* The wide characters of the bytes, where wchar_t is not Unicode */
	if (!unicode) (void)koi8_locale_wchars(table);

	(void)memset(&state, 0, sizeof(state));

	while (left)
	{
		wchar_t wc;
		size_t n = mbrtowc(&wc, src, left, &state);
		int c;

		/* Not a character, or one cut short: one '?' for a byte */
		if ((n == (size_t)-1) || (n == (size_t)-2) || (n == 0))
		{
			c = '?';
			n = 1;
			(void)memset(&state, 0, sizeof(state));
		}

		/* ASCII (wchar_t may be signed or not) */
		else if ((unsigned long)wc < 0x80)
		{
			c = (int)wc;
		}

		/* A code point */
		else if (unicode)
		{
			c = ucs_to_koi8_fallback((u32b)wc);
		}

		/* The wide character of a byte, or none */
		else
		{
			c = koi8_from_locale_wchar(table, wc);
			if (c < 0) c = '?';
		}

		/* Leave room for the final '\0' */
		if (len + 1 < size) dst[len] = (char)c;

		len++;
		src += n;
		left -= n;
	}

	/* Terminate */
	if (size) dst[(len < size) ? len : size - 1] = '\0';

	return (len);
}
