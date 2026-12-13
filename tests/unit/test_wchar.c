/* File: tests/unit/test_wchar.c */

/*
 * Unit tests of the characters of the terminal in src/z-koi8.c:
 * koi8_to_ascii(), koi8_locale_wchar_is_unicode(), koi8_locale_wchars()
 * and koi8_from_locale_wchar().  The curses front-end (src/main-gcu.c)
 * shows every KOI8-R byte as the wide character that
 * koi8_locale_wchars() gives for it.  Run by tests/unit/run.sh; see
 * "tests/unit/run.sh" in tests/README.md.
 *
 * This file is plain ASCII.
 *
 * - koi8_to_ascii() of all 256 bytes: printable ASCII, one character
 *   for each kind of box drawing character, block and sign.
 * - koi8_from_locale_wchar() with a table made up here.
 * - In each locale of locales[] that the system has:
 *   koi8_locale_wchar_is_unicode(), and the table of
 *   koi8_locale_wchars(): ASCII, the control characters, every other
 *   byte either its own character (printable, one cell, the right
 *   character in the character set of the locale) or its ASCII
 *   replacement; the Russian letters are never replaced in a Cyrillic
 *   locale; the number of replacements; koi8_from_locale_wchar() back.
 *   For each locale the test prints what it found.
 */

/* wcwidth() of glibc, as in src/z-koi8.c */
#ifndef _GNU_SOURCE
# define _GNU_SOURCE
#endif

#include <locale.h>
#include <langinfo.h>
#include <limits.h>
#include <wchar.h>
#include <wctype.h>
#include <iconv.h>

#include "z-koi8.h"


/**** A small test framework (as in test_koi8.c) ****/

/* All checks, failed checks, failed checks of the current test */
static long checks;
static long failures;
static long test_failures;

/* The failed checks that are shown, in each test */
#define MAX_REPORTS	20

/*
 * Count a check.  If ok is false, count a failure and show it (the
 * first MAX_REPORTS of a test) with the line of the check.
 */
static void check_at(int line, int ok, const char *fmt, ...)
{
	va_list vp;

	checks++;
	if (ok) return;

	failures++;
	test_failures++;
	if (test_failures > MAX_REPORTS) return;

	printf("    line %d: ", line);
	va_start(vp, fmt);
	vprintf(fmt, vp);
	va_end(vp);
	printf("\n");
}

#define CHECK(ok, ...)	check_at(__LINE__, (ok), __VA_ARGS__)

#define N_OF(a)	((int)(sizeof(a) / sizeof((a)[0])))


/**** koi8_to_ascii() ****/

/*
 * The replacements of the signs: the KOI8-R byte and its ASCII
 * character
 */
static const struct
{
	byte koi8;
	char ascii;
} signs[] =
{
	{ 0x93, '|' },	/* U+2320 top half integral */
	{ 0x95, '.' },	/* U+2219 bullet operator */
	{ 0x96, 'v' },	/* U+221A square root */
	{ 0x97, '~' },	/* U+2248 almost equal to */
	{ 0x98, '<' },	/* U+2264 less-than or equal to */
	{ 0x99, '>' },	/* U+2265 greater-than or equal to */
	{ 0x9A, ' ' },	/* U+00A0 no-break space */
	{ 0x9B, '|' },	/* U+2321 bottom half integral */
	{ 0x9C, 'o' },	/* U+00B0 degree sign */
	{ 0x9D, '2' },	/* U+00B2 superscript two */
	{ 0x9E, '.' },	/* U+00B7 middle dot */
	{ 0x9F, '/' },	/* U+00F7 division sign */
	{ 0xBF, 'c' }	/* U+00A9 copyright sign */
};

/*
 * koi8_to_ascii() of every byte: printable ASCII; ASCII as it is; '?'
 * for the control characters and the letters; '-' '|' '=' '+' for the
 * box drawing characters by their kind; '#' for the blocks; the signs
 * of signs[]
 */
static void test_to_ascii(void)
{
	int c, i;

	for (c = 0; c < 256; c++)
	{
		int a = koi8_to_ascii((byte)c);
		u32b u = koi8_to_ucs((byte)c);

		CHECK((a >= 0x20) && (a <= 0x7E), "%02X: %02X is not printable ASCII",
		      c, a);

		/* ASCII */
		if ((c < 0x20) || (c == 0x7F))
		{
			CHECK(a == '?', "%02X: '%c', not '?'", c, a);
		}
		else if (c < 0x80)
		{
			CHECK(a == c, "%02X: '%c', not itself", c, a);
		}

		/* Letters */
		else if (koi8_isalpha(c))
		{
			CHECK(a == '?', "letter %02X: '%c', not '?'", c, a);
		}

		/* Box drawing: lines, then corners, tees and crosses */
		else if ((u >= 0x2500) && (u <= 0x257F))
		{
			int want = '+';

			if (u == 0x2500) want = '-';
			if (u == 0x2550) want = '=';
			if ((u == 0x2502) || (u == 0x2551)) want = '|';

			CHECK(a == want, "%02X (U+%04lX): '%c', not '%c'", c,
			      (unsigned long)u, a, want);
		}

		/* Blocks, shades and the black square */
		else if (((u >= 0x2580) && (u <= 0x259F)) || (u == 0x25A0))
		{
			CHECK(a == '#', "%02X (U+%04lX): '%c', not '#'", c,
			      (unsigned long)u, a);
		}

		/* The signs */
		else
		{
			for (i = 0; i < N_OF(signs); i++)
			{
				if (signs[i].koi8 == c) break;
			}

			CHECK(i < N_OF(signs), "%02X (U+%04lX): not in signs[]", c,
			      (unsigned long)u);
			if (i < N_OF(signs))
			{
				CHECK(a == signs[i].ascii, "%02X (U+%04lX): '%c', not '%c'",
				      c, (unsigned long)u, a, signs[i].ascii);
			}
		}
	}

	/* The walls of lib/pref/font-gcu.prf */
	CHECK(koi8_to_ascii(0x90) == '#', "0x90: not '#'");
	CHECK(koi8_to_ascii(0x91) == '#', "0x91: not '#'");
}


/**** koi8_from_locale_wchar() with a table made here ****/

/*
 * A table as koi8_locale_wchars() makes it: ASCII; '?' for the
 * control characters; Unicode for 0x80-0xFF, but ASCII for 0x90 (light
 * shade) and 0xC1 (the small letter a)
 */
static void test_from_wchar_table(void)
{
	wchar_t table[KOI8_WCHARS];
	int c;

	for (c = 0; c < KOI8_WCHARS; c++)
	{
		if (c < 0x80) table[c] = (wchar_t)koi8_to_ascii((byte)c);
		else table[c] = (wchar_t)koi8_to_ucs((byte)c);
	}
	table[0x90] = (wchar_t)'#';
	table[0xC1] = (wchar_t)'?';

	/* ASCII and the control characters come back as they are */
	for (c = 0; c < 0x80; c++)
	{
		CHECK(koi8_from_locale_wchar(table, (wchar_t)c) == c,
		      "U+%04X: %d", c, koi8_from_locale_wchar(table, (wchar_t)c));
	}

	/* Every character of 0x80-0xFF that is in the table */
	for (c = 0x80; c < KOI8_WCHARS; c++)
	{
		wchar_t w = (wchar_t)koi8_to_ucs((byte)c);
		int want = ((c == 0x90) || (c == 0xC1)) ? -1 : c;

		CHECK(koi8_from_locale_wchar(table, w) == want, "U+%04lX: %d, not %d",
		      (unsigned long)w, koi8_from_locale_wchar(table, w), want);
	}

	/* Not in KOI8-R, or no character at all */
	CHECK(koi8_from_locale_wchar(table, (wchar_t)0x20AC) == -1,
	      "U+20AC: not -1");
	CHECK(koi8_from_locale_wchar(table, (wchar_t)0x00C1) == -1,
	      "U+00C1: not -1");
	CHECK(koi8_from_locale_wchar(table, (wchar_t)0x10000) == -1,
	      "U+10000: not -1");
	CHECK(koi8_from_locale_wchar(table, (wchar_t)-1) == -1, "-1: not -1");
}


/**** The locales ****/

/*
 * What a locale is: no Russian letters; UTF-8; a single-byte Cyrillic
 * character set; another
 */
enum
{
	KIND_NONE,
	KIND_UTF8,
	KIND_CYRILLIC
};

/*
 * The locales to try.  A locale that the system does not have is
 * skipped, but C and POSIX must be there.
 *
 * kind: see above.  bytes: how to check the bytes of the Russian letters
 * (below).  unicode: whether wchar_t is Unicode, on macOS (in glibc it
 * always is).  replaced: how many of the bytes 0x80-0xFF get an ASCII
 * character on macOS and in glibc, or -1 for any number.
 */
enum
{
	BYTES_ANY,	/* iconv(3) from the character set of the locale only */
	BYTES_KOI8R,	/* the byte itself */
	BYTES_CP1251,	/* as CP1251 (a-ya at 0xE0-0xFF, io 0xB8, IO 0xA8) */
	BYTES_ISO88595	/* as ISO-8859-5 (a-ya at 0xD0-0xEF, io 0xF1, IO 0xA1) */
};

static const struct
{
	const char *name;
	int kind;
	int bytes;
	bool apple_unicode;
	int apple_replaced;
	int glibc_replaced;
} locales[] =
{
	{ "C", KIND_NONE, BYTES_ANY, TRUE, 128, 128 },
	{ "POSIX", KIND_NONE, BYTES_ANY, TRUE, 128, 128 },

	{ "C.UTF-8", KIND_UTF8, BYTES_ANY, TRUE, 0, 0 },
	{ "ru_RU.UTF-8", KIND_UTF8, BYTES_ANY, TRUE, 0, 0 },
	{ "en_US.UTF-8", KIND_UTF8, BYTES_ANY, TRUE, 0, 0 },

	/* The box drawing characters are not printable in the macOS locale */
	{ "ru_RU.KOI8-R", KIND_CYRILLIC, BYTES_KOI8R, FALSE, 62, 0 },
	{ "ru_RU.koi8r", KIND_CYRILLIC, BYTES_KOI8R, FALSE, 62, 0 },

	{ "ru_RU.CP1251", KIND_CYRILLIC, BYTES_CP1251, FALSE, -1, -1 },
	{ "ru_RU.ISO8859-5", KIND_CYRILLIC, BYTES_ISO88595, FALSE, -1, -1 },
	{ "ru_RU.CP866", KIND_CYRILLIC, BYTES_ANY, FALSE, -1, -1 },
	{ "uk_UA.KOI8-U", KIND_CYRILLIC, BYTES_ANY, FALSE, -1, -1 },

	{ "en_US.ISO8859-1", KIND_NONE, BYTES_ANY, TRUE, -1, -1 },
	{ "en_US.US-ASCII", KIND_NONE, BYTES_ANY, TRUE, 128, 128 }
};


/*
 * The byte of the Russian letter u (U+0401, U+0410-U+044F, U+0451) in
 * the character set bytes, or -1 if not known
 */
static int letter_byte(int bytes, u32b u)
{
	switch (bytes)
	{
		case BYTES_KOI8R:
			return (ucs_to_koi8(u));

		case BYTES_CP1251:
			if (u == 0x0401) return (0xA8);
			if (u == 0x0451) return (0xB8);
			return ((int)(u - 0x0410 + 0xC0));

		case BYTES_ISO88595:
			if (u == 0x0401) return (0xA1);
			if (u == 0x0451) return (0xF1);
			return ((int)(u - 0x0410 + 0xB0));
	}

	return (-1);
}


/*
 * The bytes of the character set of the locale for the n bytes at buf,
 * converted to UTF-8 with iconv(3) and then to KOI8-R, as one byte; or
 * -1.  (This direction is safe on macOS too: the bytes are a character
 * of that character set.)
 */
static int bytes_to_koi8(const char *buf, int n)
{
	iconv_t cd = iconv_open("UTF-8", nl_langinfo(CODESET));
	char in[16], out[16];
	char *inp = in, *outp = out;
	size_t inleft = (size_t)n, outleft = sizeof(out) - 1;
	char koi8[16];
	int result = -1;

	if (cd == (iconv_t)-1) return (-1);

	memcpy(in, buf, (size_t)n);
	if ((iconv(cd, &inp, &inleft, &outp, &outleft) != (size_t)-1) &&
	    !inleft)
	{
		*outp = '\0';
		if (koi8_from_utf8(koi8, sizeof(koi8), out) == 1)
		{
			result = (byte)koi8[0];
		}
	}

	(void)iconv_close(cd);

	return (result);
}


/*
 * Check the table of koi8_locale_wchars() in locale i, which is set
 */
static void check_table(int i, const wchar_t *table, int replaced,
                        bool unicode)
{
	const char *name = locales[i].name;
	int c, count = 0, letters = 0;

	for (c = 0; c < KOI8_WCHARS; c++)
	{
		wchar_t w = table[c];
		char buf[MB_LEN_MAX];
		int n;

		/* ASCII, and the control characters */
		if (c < 0x80)
		{
			CHECK(w == (wchar_t)koi8_to_ascii((byte)c),
			      "%s: %02X: U+%04lX", name, c, (unsigned long)w);
			continue;
		}

		/* An ASCII replacement */
		if ((unsigned long)w < 0x80)
		{
			count++;
			CHECK(w == (wchar_t)koi8_to_ascii((byte)c),
			      "%s: %02X: U+%04lX, not its replacement", name, c,
			      (unsigned long)w);

			/* Never a letter in a Cyrillic locale */
			CHECK(!koi8_isalpha(c) || (locales[i].kind == KIND_NONE),
			      "%s: letter %02X replaced", name, c);

			/* Not a KOI8-R byte for the keyboard */
			CHECK(koi8_from_locale_wchar(table, w) == (int)w,
			      "%s: %02X: back %d", name, c,
			      koi8_from_locale_wchar(table, w));
			continue;
		}

		/* Its own character: printable, one cell */
		CHECK(iswprint((wint_t)w), "%s: %02X: U+%04lX not printable", name,
		      c, (unsigned long)w);
		CHECK(wcwidth(w) == 1, "%s: %02X: U+%04lX %d cells", name, c,
		      (unsigned long)w, wcwidth(w));

		/* The character */
		if (unicode)
		{
			CHECK(w == (wchar_t)koi8_to_ucs((byte)c), "%s: %02X: U+%04lX",
			      name, c, (unsigned long)w);
		}

		/* Its bytes in the character set of the locale */
		(void)wctomb(NULL, 0);
		n = wctomb(buf, w);
		CHECK(n > 0, "%s: %02X: U+%04lX: no bytes", name, c,
		      (unsigned long)w);
		if (n > 0)
		{
			int want = letter_byte(locales[i].bytes, koi8_to_ucs((byte)c));

			/* The bytes are the character, by iconv */
			CHECK(bytes_to_koi8(buf, n) == c, "%s: %02X: bytes give %d",
			      name, c, bytes_to_koi8(buf, n));

			/* The bytes of a letter of a known character set */
			if (koi8_isalpha(c) && (want >= 0))
			{
				letters++;
				CHECK((n == 1) && ((byte)buf[0] == want),
				      "%s: letter %02X: %d bytes, %02X, not %02X", name, c, n,
				      (unsigned)(byte)buf[0], (unsigned)want);
			}
		}

		/* The keyboard gives it back */
		CHECK(koi8_from_locale_wchar(table, w) == c, "%s: %02X: back %d",
		      name, c, koi8_from_locale_wchar(table, w));
	}

	CHECK(count == replaced, "%s: %d replaced, but returned %d", name, count,
	      replaced);

	if (locales[i].bytes != BYTES_ANY)
	{
		CHECK(letters == 66, "%s: %d letters checked", name, letters);
	}
}


/*
 * koi8_locale_wchar_is_unicode() and koi8_locale_wchars() in each
 * locale of locales[] that the system has
 */
static void test_locales(void)
{
	int i, tried = 0;

	for (i = 0; i < N_OF(locales); i++)
	{
		const char *name = locales[i].name;
		wchar_t table[KOI8_WCHARS];
		bool unicode, want_unicode;
		int replaced, want_replaced;

		if (!setlocale(LC_CTYPE, name))
		{
			CHECK(strcmp(name, "C") && strcmp(name, "POSIX"),
			      "locale %s: not on this system", name);
			printf("    locale %-16s not on this system, skipped\n", name);
			continue;
		}

		tried++;
		unicode = koi8_locale_wchar_is_unicode();
		replaced = koi8_locale_wchars(table);

		printf("    locale %-16s CODESET \"%s\", wchar_t %s, %3d of 128 "
		       "replaced, 0x91 as U+%04lX, 0xC1 as U+%04lX\n", name,
		       nl_langinfo(CODESET), unicode ? "Unicode" : "not Unicode",
		       replaced, (unsigned long)table[0x91],
		       (unsigned long)table[0xC1]);

#ifdef __APPLE__
		want_unicode = locales[i].apple_unicode;
		want_replaced = locales[i].apple_replaced;
#else
		want_unicode = TRUE;
		want_replaced = locales[i].glibc_replaced;
#endif

		CHECK(!unicode == !want_unicode, "locale %s: wchar_t %s Unicode",
		      name, unicode ? "is" : "is not");
		CHECK((want_replaced < 0) || (replaced == want_replaced),
		      "locale %s: %d replaced, not %d", name, replaced, want_replaced);

		/* A UTF-8 locale shows every character */
		if (locales[i].kind == KIND_UTF8)
		{
			CHECK(table[0x91] == (wchar_t)0x2592, "locale %s: 0x91", name);
		}

		check_table(i, table, replaced, unicode);
	}

	printf("    %d of %d locales on this system\n", tried, N_OF(locales));

	(void)setlocale(LC_CTYPE, "C");
}


/**** Main ****/

static const struct
{
	void (*func)(void);
	const char *name;
} tests[] =
{
	{ test_to_ascii, "koi8_to_ascii(): all bytes" },
	{ test_from_wchar_table, "koi8_from_locale_wchar(): a table made here" },
	{ test_locales, "koi8_locale_wchar_is_unicode(), koi8_locale_wchars(), "
	                "koi8_from_locale_wchar(): the locales of this system" }
};

int main(void)
{
	int n = (int)(sizeof(tests) / sizeof(tests[0]));
	int i, failed = 0;

	for (i = 0; i < n; i++)
	{
		long before = checks;

		test_failures = 0;
		tests[i].func();

		if (test_failures)
		{
			failed++;
			printf("test_wchar: FAILED %2d. %s (%ld of %ld checks failed)\n",
			       i + 1, tests[i].name, test_failures, checks - before);
		}
		else
		{
			printf("test_wchar: ok     %2d. %s (%ld checks)\n", i + 1,
			       tests[i].name, checks - before);
		}
	}

	if (failed)
	{
		printf("test_wchar: FAIL: %d of %d tests failed (%ld of %ld checks)\n",
		       failed, n, failures, checks);
		return (1);
	}

	printf("test_wchar: OK: %d tests passed (%ld checks)\n", n, checks);
	return (0);
}
