/* File: tests/unit/test_koi8.c */

/*
 * Unit tests of src/z-koi8.c, the KOI8-R and Unicode module.  Built and
 * run by tests/unit/run.sh; see "tests/unit/run.sh" in tests/README.md.
 *
 * This file is plain ASCII: every byte above 0x7F in a string is written
 * as a \x escape.  The compiler takes an escape as the byte it names,
 * whatever -fexec-charset says.  A character itself would be converted
 * to KOI8-R, and GCC on macOS quietly puts something else in place of a
 * character that KOI8-R does not have (for example "<<" for U+00AB), so
 * a test of the replacements would test the wrong input.
 *
 * The expected values come from outside the module where possible:
 *   - iconv(3) of the C library for the table;
 *   - the Unicode case pairs for the case of the letters;
 *   - <ctype.h> in the C locale for the ASCII classes;
 *   - the UTF-8 rules of the Unicode standard (table 3-7, and one
 *     replacement for every maximal subpart of a bad sequence) for the
 *     decoding; the vectors of test_broken_utf8() agree with the UTF-8
 *     decoder of Python 3, errors='replace'.
 */

#include <iconv.h>

#include "z-koi8.h"


/**** A small test framework ****/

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


/*
 * The n bytes at s (up to the '\0' if n is negative) as text with \x
 * escapes, for messages.  The result is in one of four buffers that are
 * used in turn, so a message can show up to four strings.
 */
static const char *show(const char *s, long n)
{
	static char bufs[4][256];
	static int which = 0;
	char *buf = bufs[which];
	size_t len = 0;
	long i;

	which = (which + 1) % 4;
	if (n < 0) n = (long)strlen(s);

	buf[len++] = '"';
	for (i = 0; (i < n) && (len < sizeof(bufs[0]) - 8); i++)
	{
		byte c = (byte)s[i];

		if ((c >= 0x20) && (c < 0x7F) && (c != '"') && (c != '\\'))
			buf[len++] = (char)c;
		else
			len += (size_t)sprintf(buf + len, "\\x%02X", c);
	}
	buf[len++] = '"';
	if (i < n)
	{
		strcpy(buf + len, "...");
		len += 3;
	}
	buf[len] = '\0';

	return (buf);
}


/**** Helpers ****/

/*
 * The KOI8-R byte of each code point below U+10000 (-1 if none), made
 * from koi8_to_ucs() by inverse_build().  test_table_iconv() checks
 * koi8_to_ucs() against iconv(3).
 */
static int inverse[0x10000];

/*
 * Fill inverse[].  Check that the 256 code points are below U+10000 and
 * all different.
 */
static void inverse_build(void)
{
	long i;
	int b;

	for (i = 0; i < 0x10000; i++) inverse[i] = -1;

	for (b = 0; b < 256; b++)
	{
		u32b u = koi8_to_ucs((byte)b);

		CHECK(u < 0x10000, "byte 0x%02X: U+%04lX is not below U+10000",
		      b, (unsigned long)u);
		if (u >= 0x10000) continue;

		CHECK(inverse[u] < 0, "bytes 0x%02X and 0x%02X are both U+%04lX",
		      inverse[u], b, (unsigned long)u);
		inverse[u] = b;
	}
}


/*
 * The replacements of decision 7 (see z-koi8.h), written out again here
 */
static const struct
{
	u32b ucs;
	char c;
} decision7[] =
{
	{ 0x00AB, '"' }, { 0x00BB, '"' },
	{ 0x201E, '"' }, { 0x201C, '"' }, { 0x201D, '"' },
	{ 0x2018, '\'' }, { 0x2019, '\'' },
	{ 0x2014, '-' }, { 0x2013, '-' },
	{ 0x2116, 'N' }
};

#define N_DECISION7	((int)(sizeof(decision7) / sizeof(decision7[0])))

/*
 * The byte that a valid code point u must become: its KOI8-R byte, a
 * replacement, or '?'.  Needs inverse[].
 */
static int expected_byte(u32b u)
{
	int i;

	if ((u < 0x10000) && (inverse[u] >= 0)) return (inverse[u]);

	for (i = 0; i < N_DECISION7; i++)
	{
		if (decision7[i].ucs == u) return ((byte)decision7[i].c);
	}

	return ('?');
}


/*
 * Encode u in UTF-8 in exactly len bytes (1-4), and terminate.  Values
 * that UTF-8 does not allow (overlong forms, surrogates, code points
 * above U+10FFFF) are encoded the same way, for the tests of bad input.
 * Return len.
 */
static int encode(char *buf, u32b u, int len)
{
	switch (len)
	{
		case 1:
			buf[0] = (char)u;
			break;

		case 2:
			buf[0] = (char)(0xC0 | (u >> 6));
			buf[1] = (char)(0x80 | (u & 0x3F));
			break;

		case 3:
			buf[0] = (char)(0xE0 | (u >> 12));
			buf[1] = (char)(0x80 | ((u >> 6) & 0x3F));
			buf[2] = (char)(0x80 | (u & 0x3F));
			break;

		default:
			buf[0] = (char)(0xF0 | (u >> 18));
			buf[1] = (char)(0x80 | ((u >> 12) & 0x3F));
			buf[2] = (char)(0x80 | ((u >> 6) & 0x3F));
			buf[3] = (char)(0x80 | (u & 0x3F));
			break;
	}
	buf[len] = '\0';

	return (len);
}

/*
 * The length of the shortest UTF-8 form of u
 */
static int utf8_len(u32b u)
{
	if (u < 0x80) return (1);
	if (u < 0x800) return (2);
	if (u < 0x10000) return (3);
	return (4);
}


/*
 * Convert the n bytes at in with iconv descriptor cd into out (room for
 * size bytes).  Return the length of the result, or -1 if iconv()
 * failed or did not take all the input.
 */
static long conv(iconv_t cd, const char *in, size_t n, char *out, size_t size)
{
	char *ip = (char *)in;
	char *op = out;
	size_t il = n;
	size_t ol = size;

	if ((iconv(cd, &ip, &il, &op, &ol) == (size_t)-1) || il)
	{
		/* Back to the initial state */
		iconv(cd, NULL, NULL, NULL, NULL);
		return (-1);
	}

	return ((long)(op - out));
}

/*
 * The 4 bytes of a little-endian 32-bit value
 */
static u32b get32(const char *p)
{
	const byte *b = (const byte *)p;

	return ((u32b)b[0] | ((u32b)b[1] << 8) | ((u32b)b[2] << 16) |
	        ((u32b)b[3] << 24));
}

static void put32(char *p, u32b u)
{
	p[0] = (char)(u & 0xFF);
	p[1] = (char)((u >> 8) & 0xFF);
	p[2] = (char)((u >> 16) & 0xFF);
	p[3] = (char)((u >> 24) & 0xFF);
}

/*
 * Open an iconv descriptor; a failure is a failed check
 */
static iconv_t open_iconv(const char *to, const char *from)
{
	iconv_t cd = iconv_open(to, from);

	CHECK(cd != (iconv_t)-1, "iconv_open(\"%s\", \"%s\") failed", to, from);

	return (cd);
}


/**** The tests ****/

/*
 * koi8_to_ucs() against iconv(3), for all 256 bytes.  Also the way back
 * to KOI8-R, and the UTF-8 of koi8_to_utf8().
 *
 * iconv() is not asked about characters that KOI8-R does not have: the
 * iconv of macOS quietly gives a similar character for many of them
 * (U+00A1 becomes '!').  ucs_to_koi8() of those is checked against the
 * table in test_reverse().
 */
static void test_table_iconv(void)
{
	iconv_t to32 = open_iconv("UTF-32LE", "KOI8-R");
	iconv_t from32 = open_iconv("KOI8-R", "UTF-32LE");
	iconv_t to8 = open_iconv("UTF-8", "KOI8-R");
	iconv_t from8 = open_iconv("KOI8-R", "UTF-8");
	char all[256], all8[256 * KOI8_UTF8_MAX + 1], out[256 * 4];
	int b;
	long n;
	size_t len;

	if ((to32 == (iconv_t)-1) || (from32 == (iconv_t)-1) ||
	    (to8 == (iconv_t)-1) || (from8 == (iconv_t)-1))
	{
		if (to32 != (iconv_t)-1) iconv_close(to32);
		if (from32 != (iconv_t)-1) iconv_close(from32);
		if (to8 != (iconv_t)-1) iconv_close(to8);
		if (from8 != (iconv_t)-1) iconv_close(from8);
		return;
	}

	for (b = 0; b < 256; b++)
	{
		char in[1], u32[4], mine[8];
		u32b u;

		/* KOI8-R -> code point */
		in[0] = (char)b;
		n = conv(to32, in, 1, out, sizeof(out));
		u = (n == 4) ? get32(out) : 0xFFFFFFFFUL;
		CHECK((n == 4) && (koi8_to_ucs((byte)b) == u),
		      "byte 0x%02X: koi8_to_ucs() gives U+%04lX, iconv U+%04lX "
		      "(%ld bytes)", b, (unsigned long)koi8_to_ucs((byte)b),
		      (unsigned long)u, n);

		/* Code point -> KOI8-R */
		put32(u32, koi8_to_ucs((byte)b));
		n = conv(from32, u32, 4, out, sizeof(out));
		CHECK((n == 1) && ((byte)out[0] == b),
		      "U+%04lX: iconv gives %s, not byte 0x%02X",
		      (unsigned long)koi8_to_ucs((byte)b),
		      show(out, (n > 0) ? n : 0), b);

		/* KOI8-R -> UTF-8 (the byte 0 ends a string) */
		if (b == 0) continue;
		n = conv(to8, in, 1, out, sizeof(out));
		all[0] = (char)b;
		all[1] = '\0';
		len = koi8_to_utf8(mine, sizeof(mine), all);
		CHECK((n > 0) && (len == (size_t)n) && !memcmp(mine, out, len),
		      "byte 0x%02X: koi8_to_utf8() gives %s, iconv %s", b,
		      show(mine, (long)len), show(out, (n > 0) ? n : 0));
	}

	/* The bytes 1-255 as one string, both ways */
	for (b = 1; b < 256; b++) all[b - 1] = (char)b;
	all[255] = '\0';

	n = conv(to8, all, 255, out, sizeof(out));
	len = koi8_to_utf8(all8, sizeof(all8), all);
	CHECK((n > 0) && (len == (size_t)n) && !memcmp(all8, out, len),
	      "bytes 1-255: koi8_to_utf8() and iconv differ (%lu and %ld bytes)",
	      (unsigned long)len, n);

	n = conv(from8, all8, len, out, sizeof(out));
	CHECK((n == 255) && !memcmp(out, all, 255),
	      "bytes 1-255: iconv does not take the UTF-8 back (%ld bytes)", n);

	iconv_close(to32);
	iconv_close(from32);
	iconv_close(to8);
	iconv_close(from8);
}


/*
 * All 256 bytes: KOI8-R -> UTF-8 -> KOI8-R gives the same bytes
 */
static void test_round_trip(void)
{
	char all[256], all8[256 * KOI8_UTF8_MAX + 1], back[300];
	size_t len, max = 0;
	int b;

	for (b = 1; b < 256; b++)
	{
		char k[2], u8[8], k2[4];
		size_t n;

		k[0] = (char)b;
		k[1] = '\0';

		/* One character */
		len = koi8_to_utf8(u8, sizeof(u8), k);
		CHECK((len >= 1) && (len <= KOI8_UTF8_MAX) && (strlen(u8) == len),
		      "byte 0x%02X: koi8_to_utf8() returns %lu for %s", b,
		      (unsigned long)len, show(u8, -1));
		if (len > max) max = len;

		/* And back */
		n = koi8_from_utf8(k2, sizeof(k2), u8);
		CHECK((n == 1) && (k2[0] == k[0]) && (k2[1] == '\0'),
		      "byte 0x%02X: %s comes back as %s", b, show(u8, -1),
		      show(k2, -1));
	}
	CHECK(max == KOI8_UTF8_MAX, "the longest character takes %lu bytes, "
	      "KOI8_UTF8_MAX is %d", (unsigned long)max, KOI8_UTF8_MAX);

	/* All of them in one string */
	for (b = 1; b < 256; b++) all[b - 1] = (char)b;
	all[255] = '\0';
	len = koi8_to_utf8(all8, sizeof(all8), all);
	CHECK((len < sizeof(all8)) && (strlen(all8) == len),
	      "bytes 1-255: koi8_to_utf8() returns %lu", (unsigned long)len);
	len = koi8_from_utf8(back, sizeof(back), all8);
	CHECK((len == 255) && !strcmp(back, all),
	      "bytes 1-255 come back as %s", show(back, -1));

	/* The code points too, the byte 0 among them */
	for (b = 0; b < 256; b++)
	{
		u32b u = koi8_to_ucs((byte)b);

		CHECK(ucs_to_koi8(u) == b, "byte 0x%02X -> U+%04lX -> %d", b,
		      (unsigned long)u, ucs_to_koi8(u));
		CHECK(ucs_to_koi8_fallback(u) == b,
		      "byte 0x%02X -> U+%04lX -> fallback %d", b,
		      (unsigned long)u, ucs_to_koi8_fallback(u));
	}

	/* The empty string */
	strcpy(back, "x");
	CHECK((koi8_to_utf8(back, sizeof(back), "") == 0) && !back[0],
	      "koi8_to_utf8(\"\") gives %s", show(back, -1));
	strcpy(back, "x");
	CHECK((koi8_from_utf8(back, sizeof(back), "") == 0) && !back[0],
	      "koi8_from_utf8(\"\") gives %s", show(back, -1));
}


/*
 * ucs_to_koi8() for every code point: the byte whose koi8_to_ucs() it is,
 * or -1
 */
static void test_reverse(void)
{
	u32b u;
	long found = 0;
	static const u32b beyond[] =
	{
		0x110000UL, 0x1FFFFFUL, 0x7FFFFFFFUL, 0xFFFFFFFFUL,
		0x10000UL + 0x00A0, 0x10000UL + 0x0430
	};
	size_t i;

	inverse_build();

	for (u = 0; u <= 0x10FFFF; u++)
	{
		int want = (u < 0x10000) ? inverse[u] : -1;
		int got = ucs_to_koi8(u);

		CHECK(got == want, "ucs_to_koi8(U+%04lX) gives %d, not %d",
		      (unsigned long)u, got, want);
		if (got >= 0) found++;
	}
	CHECK(found == 256, "%ld code points have a KOI8-R byte, not 256",
	      found);

	for (i = 0; i < sizeof(beyond) / sizeof(beyond[0]); i++)
	{
		CHECK(ucs_to_koi8(beyond[i]) == -1, "ucs_to_koi8(0x%lX) gives %d",
		      (unsigned long)beyond[i], ucs_to_koi8(beyond[i]));
	}
}


/*
 * The replacements of decision 7, and '?' for the rest
 */
static void test_fallback(void)
{
	/* Characters that are not in KOI8-R and become '?' */
	static const u32b others[] =
	{
		0x0080, 0x009F, 0x00A1, 0x00AD, 0x00B4, 0x00D7, 0x00E4,
		0x0404, 0x0406, 0x0456, 0x0457, 0x045E, 0x0490, 0x0491,
		0x2010, 0x2011, 0x2012, 0x2015, 0x201A, 0x201B, 0x201F,
		0x2022, 0x2026, 0x2039, 0x203A, 0x20AC, 0x2122, 0x2212,
		0x22C5, 0xD800, 0xDFFF, 0xFEFF, 0xFF01, 0xFFFD, 0xFFFF,
		0x1F600, 0x10FFFF, 0x110000, 0xFFFFFFFFUL
	};

	/*
	 * A sentence with all the replaced characters, the euro sign and an
	 * ellipsis (each becomes '?'), and some KOI8-R characters (Cyrillic,
	 * io, IO, box drawing, medium shade, degree):
	 * <<Test>> -- ,,da``, `net', ''ok'' No 5 - E10... io IO
	 */
	static const char sentence[] =
		"\xC2\xAB\xD0\xA2\xD0\xB5\xD1\x81\xD1\x82\xC2\xBB \xE2\x80\x94 "
		"\xE2\x80\x9E\xD0\xB4\xD0\xB0\xE2\x80\x9C, \xE2\x80\x98\xD0\xBD"
		"\xD0\xB5\xD1\x82\xE2\x80\x99, \xE2\x80\x9Dok\xE2\x80\x9D \xE2"
		"\x84\x96 5 \xE2\x80\x93 \xE2\x82\xAC" "10\xE2\x80\xA6 \xD1\x91"
		"\xD0\x81 \xE2\x95\x90\xE2\x96\x92\xC2\xB0";
	static const char koi8[] =
		"\"\xF4\xC5\xD3\xD4\" - \"\xC4\xC1\", '\xCE\xC5\xD4', \"ok\" N 5 - "
		"?10? \xA3\xB3 \xA0\x91\x9C";

	char buf[100];
	size_t i, len;
	u32b u;

	inverse_build();

	for (i = 0; i < (size_t)N_DECISION7; i++)
	{
		u = decision7[i].ucs;
		CHECK(ucs_to_koi8(u) == -1, "U+%04lX is in KOI8-R: %d",
		      (unsigned long)u, ucs_to_koi8(u));
		CHECK(ucs_to_koi8_fallback(u) == (byte)decision7[i].c,
		      "U+%04lX becomes %d, not '%c'", (unsigned long)u,
		      ucs_to_koi8_fallback(u), decision7[i].c);
	}

	for (i = 0; i < sizeof(others) / sizeof(others[0]); i++)
	{
		u = others[i];
		CHECK(ucs_to_koi8(u) == -1, "U+%04lX is in KOI8-R: %d",
		      (unsigned long)u, ucs_to_koi8(u));
		CHECK(ucs_to_koi8_fallback(u) == '?', "U+%04lX becomes %d, not '?'",
		      (unsigned long)u, ucs_to_koi8_fallback(u));
	}

	/* Every code point */
	for (u = 0; u <= 0x10FFFF; u++)
	{
		CHECK(ucs_to_koi8_fallback(u) == expected_byte(u),
		      "U+%04lX becomes %d, not %d", (unsigned long)u,
		      ucs_to_koi8_fallback(u), expected_byte(u));
	}

	/* In a string */
	len = koi8_from_utf8(buf, sizeof(buf), sentence);
	CHECK((len == strlen(koi8)) && !strcmp(buf, koi8),
	      "the sentence gives %s, not %s", show(buf, -1), show(koi8, -1));
}


/*
 * The case of the 33 Russian letters, by the Unicode pairs: the small
 * letters U+0430-U+044F and U+0451 (io), the capital ones U+0410-U+042F
 * and U+0401 (IO)
 */
static void test_case(void)
{
	int i, letters = 0;
	bool small[256];

	for (i = 0; i < 256; i++) small[i] = FALSE;

	for (i = 0; i < 33; i++)
	{
		u32b lu = (i < 32) ? 0x0430 + (u32b)i : 0x0451;
		u32b uu = (i < 32) ? 0x0410 + (u32b)i : 0x0401;
		int lo = ucs_to_koi8(lu);
		int up = ucs_to_koi8(uu);
		signed char slo, sup;

		CHECK((lo >= 0) && (up >= 0), "U+%04lX or U+%04lX is not in KOI8-R",
		      (unsigned long)lu, (unsigned long)uu);
		if ((lo < 0) || (up < 0)) continue;
		letters++;
		small[lo] = TRUE;

		CHECK(koi8_islower(lo) && !koi8_isupper(lo) && koi8_isalpha(lo) &&
		      koi8_isprint(lo), "small U+%04lX (0x%02X): classes %d %d %d %d",
		      (unsigned long)lu, lo, koi8_islower(lo), koi8_isupper(lo),
		      koi8_isalpha(lo), koi8_isprint(lo));
		CHECK(koi8_isupper(up) && !koi8_islower(up) && koi8_isalpha(up) &&
		      koi8_isprint(up), "capital U+%04lX (0x%02X): classes %d %d %d %d",
		      (unsigned long)uu, up, koi8_isupper(up), koi8_islower(up),
		      koi8_isalpha(up), koi8_isprint(up));

		CHECK(koi8_toupper(lo) == up, "toupper(0x%02X) is 0x%02X, not 0x%02X",
		      lo, koi8_toupper(lo), up);
		CHECK(koi8_tolower(up) == lo, "tolower(0x%02X) is 0x%02X, not 0x%02X",
		      up, koi8_tolower(up), lo);
		CHECK(koi8_toupper(up) == up, "toupper(0x%02X) is 0x%02X",
		      up, koi8_toupper(up));
		CHECK(koi8_tolower(lo) == lo, "tolower(0x%02X) is 0x%02X",
		      lo, koi8_tolower(lo));

		/* The same, given as a signed char, as the game often does */
		slo = (signed char)lo;
		sup = (signed char)up;
		CHECK(koi8_islower(slo) && koi8_isupper(sup) && koi8_isalpha(slo) &&
		      koi8_isalpha(sup) && (koi8_toupper(slo) == up) &&
		      (koi8_tolower(sup) == lo), "0x%02X/0x%02X as signed char",
		      lo, up);

		/* Where the specification puts them */
		if (i < 32)
		{
			CHECK((lo >= 0xC0) && (lo <= 0xDF) && (up == lo + 0x20),
			      "U+%04lX is 0x%02X, U+%04lX is 0x%02X",
			      (unsigned long)lu, lo, (unsigned long)uu, up);
		}
		else
		{
			CHECK((lo == 0xA3) && (up == 0xB3), "io is 0x%02X, IO is 0x%02X",
			      lo, up);
		}
	}
	CHECK(letters == 33, "%d letters, not 33", letters);

	/* The small letters are 0xC0-0xDF and 0xA3, nothing else */
	for (i = 0x80; i < 256; i++)
	{
		bool want = ((i >= 0xC0) && (i <= 0xDF)) || (i == 0xA3);

		CHECK(small[i] == want, "byte 0x%02X: small letter %d, expected %d",
		      i, small[i], want);
	}
}


/*
 * The classes and the case of all 256 bytes: ASCII as <ctype.h> in the C
 * locale (this program does not call setlocale()), the rest as the
 * specification says
 */
static void test_classes(void)
{
	int c;

	for (c = 0; c < 256; c++)
	{
		bool alpha, upper, lower, print;
		int toup, tolow;
		int v;

		if (c < 0x80)
		{
			alpha = (isalpha(c) != 0);
			upper = (isupper(c) != 0);
			lower = (islower(c) != 0);
			print = (isprint(c) != 0);
			toup = toupper(c);
			tolow = tolower(c);
		}
		else
		{
			lower = ((c >= 0xC0) && (c <= 0xDF)) || (c == 0xA3);
			upper = (c >= 0xE0) || (c == 0xB3);
			alpha = lower || upper;
			print = TRUE;
			toup = (c == 0xA3) ? 0xB3 : lower ? c + 0x20 : c;
			tolow = (c == 0xB3) ? 0xA3 : upper ? c - 0x20 : c;
		}

		/* As an unsigned char, as a signed char, with higher bits */
		for (v = 0; v < 3; v++)
		{
			int arg = (v == 0) ? c : (v == 1) ? (int)(signed char)c :
			          c + 0x300;

			CHECK(koi8_isalpha(arg) == alpha, "isalpha(%d) is %d", arg,
			      koi8_isalpha(arg));
			CHECK(koi8_isupper(arg) == upper, "isupper(%d) is %d", arg,
			      koi8_isupper(arg));
			CHECK(koi8_islower(arg) == lower, "islower(%d) is %d", arg,
			      koi8_islower(arg));
			CHECK(koi8_isprint(arg) == print, "isprint(%d) is %d", arg,
			      koi8_isprint(arg));
			CHECK(koi8_toupper(arg) == toup, "toupper(%d) is %d, not %d",
			      arg, koi8_toupper(arg), toup);
			CHECK(koi8_tolower(arg) == tolow, "tolower(%d) is %d, not %d",
			      arg, koi8_tolower(arg), tolow);
		}
	}

	/* Some of the bytes 0x80-0xBF by name */
	CHECK(!koi8_isalpha(0x9A) && koi8_isprint(0x9A), "no-break space 0x9A");
	CHECK(!koi8_isalpha(0x91) && koi8_isprint(0x91), "medium shade 0x91");
	CHECK(!koi8_isalpha(0xBF) && koi8_isprint(0xBF), "copyright sign 0xBF");
	CHECK(!koi8_isprint(0x7F) && !koi8_isprint('\t') && koi8_isprint(' '),
	      "DEL, tab, space");
}


/*
 * koi8_letter_index()
 */
static void test_letter_index(void)
{
	int c;
	int seen[32];

	for (c = 0; c < 32; c++) seen[c] = 0;

	for (c = 0; c < 256; c++)
	{
		int want = (c >= 0xE0) ? c - 0xE0 : (c >= 0xC0) ? c - 0xC0 : -1;
		int got = koi8_letter_index(c);

		CHECK(got == want, "byte 0x%02X: %d, not %d", c, got, want);
		CHECK(koi8_letter_index((signed char)c) == want,
		      "byte 0x%02X as signed char: %d, not %d", c,
		      koi8_letter_index((signed char)c), want);

		if (got < 0) continue;

		/* A letter: the same for both cases, 0xC0 + index is the small one */
		CHECK(koi8_letter_index(koi8_toupper(c)) == got &&
		      koi8_letter_index(koi8_tolower(c)) == got,
		      "byte 0x%02X: the other case has another index", c);
		CHECK(0xC0 + got == koi8_tolower(c), "byte 0x%02X: 0xC0 + %d is not "
		      "its small letter 0x%02X", c, got, koi8_tolower(c));
		if (c < 0xE0) seen[got]++;
	}

	/* Every index once among the small letters */
	for (c = 0; c < 32; c++)
	{
		CHECK(seen[c] == 1, "index %d: %d small letters", c, seen[c]);
	}

	/* By name: yu, a, the hard sign, io, IO, Latin, digits */
	CHECK(koi8_letter_index(ucs_to_koi8(0x044E)) == 0, "yu");
	CHECK(koi8_letter_index(ucs_to_koi8(0x0430)) == 1, "a");
	CHECK(koi8_letter_index(ucs_to_koi8(0x0410)) == 1, "A");
	CHECK(koi8_letter_index(ucs_to_koi8(0x044A)) == 31, "hard sign");
	CHECK(koi8_letter_index(ucs_to_koi8(0x042A)) == 31, "capital hard sign");
	CHECK(koi8_letter_index(ucs_to_koi8(0x0451)) == -1, "io");
	CHECK(koi8_letter_index(ucs_to_koi8(0x0401)) == -1, "IO");
	CHECK((koi8_letter_index('a') == -1) && (koi8_letter_index('z') == -1) &&
	      (koi8_letter_index('A') == -1) && (koi8_letter_index('Z') == -1) &&
	      (koi8_letter_index('0') == -1) && (koi8_letter_index(0) == -1),
	      "Latin letters, digits, 0");
}


/*
 * koi8_from_utf8() of every valid UTF-8 character, in its shortest form
 */
static void test_valid_utf8(void)
{
	u32b u;
	char in[8], out[8];

	inverse_build();

	for (u = 1; u <= 0x10FFFF; u++)
	{
		size_t len;

		/* Surrogates are not characters */
		if ((u >= 0xD800) && (u <= 0xDFFF)) continue;

		encode(in, u, utf8_len(u));
		len = koi8_from_utf8(out, sizeof(out), in);
		CHECK((len == 1) && ((byte)out[0] == expected_byte(u)) && !out[1],
		      "U+%04lX %s gives %s, not 0x%02X", (unsigned long)u,
		      show(in, -1), show(out, -1), expected_byte(u));
	}
}


/*
 * Bad UTF-8: one '?' for every maximal subpart
 */
static void test_broken_utf8(void)
{
	static const struct
	{
		const char *in;
		const char *out;
	} vectors[] =
	{
		/* a stray continuation byte */
		{ "\x80", "?" },
		{ "\xBF", "?" },
		/* two stray continuation bytes */
		{ "A\x80\x80" "B", "A??B" },
		/* overlong U+0000 (C0 never starts a character) */
		{ "\xC0\x80", "??" },
		/* overlong '/' */
		{ "\xC0\xAF", "??" },
		/* overlong U+007F */
		{ "\xC1\xBF", "??" },
		/* overlong '/' in 3 bytes (E0 needs A0-BF) */
		{ "\xE0\x80\xAF", "???" },
		/* overlong U+07FF in 3 bytes */
		{ "\xE0\x9F\xBF", "???" },
		/* overlong '/' in 4 bytes (F0 needs 90-BF) */
		{ "\xF0\x80\x80\xAF", "????" },
		/* overlong U+FFFF in 4 bytes */
		{ "\xF0\x8F\xBF\xBF", "????" },
		/* surrogate U+D800 (ED needs 80-9F) */
		{ "\xED\xA0\x80", "???" },
		/* surrogate U+DFFF */
		{ "\xED\xBF\xBF", "???" },
		/* a surrogate pair (CESU-8) */
		{ "\xED\xA0\xBD\xED\xB8\x80", "??????" },
		/* U+110000 (F4 needs 80-8F) */
		{ "\xF4\x90\x80\x80", "????" },
		/* F5 never starts a character */
		{ "\xF5\x80\x80\x80", "????" },
		/* an old 5-byte form */
		{ "\xF8\x88\x80\x80\x80", "?????" },
		/* an old 6-byte form */
		{ "\xFC\x84\x80\x80\x80\x80", "??????" },
		/* FE and FF are never in UTF-8 */
		{ "\xFE", "?" },
		{ "\xFF", "?" },
		/* a UTF-16 byte order mark */
		{ "\xFE\xFF", "??" },
		/* 2 bytes cut short at the end */
		{ "\xD0", "?" },
		/* 2 bytes cut short before ASCII */
		{ "\xD0" "A", "?A" },
		/* 3 bytes cut short at the end: one '?' */
		{ "\xE2\x82", "?" },
		/* 3 bytes cut short before ASCII */
		{ "\xE2\x82" "A", "?A" },
		/* 3 bytes cut short after 1 */
		{ "\xE2", "?" },
		/* 4 bytes cut short at the end: one '?' */
		{ "\xF0\x9F\x98", "?" },
		/* 4 bytes cut short before ASCII */
		{ "\xF0\x9F\x98" "A", "?A" },
		/* 4 bytes cut short after 2 */
		{ "\xF0\x9F" "A", "?A" },
		/* 4 bytes cut short, F4 8F is a valid start */
		{ "\xF4\x8F", "?" },
		/* cut short before a valid letter */
		{ "\xE2\x82\xD0\xB0", "?\xC1" },
		/* cut short before a valid 3-byte character */
		{ "\xE1\x80\xE1\x80\x80", "??" },
		/* cut short before a no-break space */
		{ "\xC2\xC2\xA0", "?\x9A" },
		/* letter, bad byte, letter */
		{ "\xD0\xB0\xFF\xD0\xB1", "\xC1?\xC2" },
		/* a stray byte inside a word */
		{ "\xD0\x9F\xD1\x80\xD0\xB8\x80\xD0\xB2\xD0\xB5\xD1\x82",
		  "\xF0\xD2\xC9?\xD7\xC5\xD4" },
		/* valid U+0080, not in KOI8-R */
		{ "\xC2\x80", "?" },
		/* valid U+07FF, not in KOI8-R */
		{ "\xDF\xBF", "?" },
		/* valid U+0800, the lowest 3-byte character */
		{ "\xE0\xA0\x80", "?" },
		/* valid U+D7FF, just below the surrogates */
		{ "\xED\x9F\xBF", "?" },
		/* valid U+E000, just above the surrogates */
		{ "\xEE\x80\x80", "?" },
		/* valid U+FEFF (byte order mark), not in KOI8-R */
		{ "\xEF\xBB\xBF", "?" },
		/* valid U+FFFD */
		{ "\xEF\xBF\xBD", "?" },
		/* valid U+10000, the lowest 4-byte character */
		{ "\xF0\x90\x80\x80", "?" },
		/* valid U+10FFFF, the highest code point */
		{ "\xF4\x8F\xBF\xBF", "?" }
	};

	char in[16], out[16];
	size_t i, len;
	u32b u;
	int k;

	for (i = 0; i < sizeof(vectors) / sizeof(vectors[0]); i++)
	{
		len = koi8_from_utf8(out, sizeof(out), vectors[i].in);
		CHECK((len == strlen(vectors[i].out)) && !strcmp(out, vectors[i].out),
		      "%s gives %s, not %s", show(vectors[i].in, -1), show(out, -1),
		      show(vectors[i].out, -1));
	}

	/*
	 * All the overlong forms: the first byte C0 or C1 (2 bytes), E0
	 * followed by 80-9F (3 bytes), F0 followed by 80-8F (4 bytes).  Every
	 * byte is a maximal subpart of its own.
	 */
	for (u = 0; u < 0x10000; u++)
	{
		for (k = utf8_len(u) + 1; k <= 4; k++)
		{
			encode(in, u, k);
			len = koi8_from_utf8(out, sizeof(out), in);
			CHECK((len == (size_t)k) && (strspn(out, "?") == (size_t)k),
			      "overlong U+%04lX %s gives %s", (unsigned long)u,
			      show(in, -1), show(out, -1));
		}
	}

	/* Surrogates: ED A0-BF xx, three bytes, three maximal subparts */
	for (u = 0xD800; u <= 0xDFFF; u++)
	{
		encode(in, u, 3);
		len = koi8_from_utf8(out, sizeof(out), in);
		CHECK((len == 3) && !strcmp(out, "???"), "surrogate U+%04lX %s "
		      "gives %s", (unsigned long)u, show(in, -1), show(out, -1));
	}

	/* Above U+10FFFF: F4 90-BF xx xx, F5-F7 xx xx xx */
	for (u = 0x110000; u <= 0x1FFFFF; u++)
	{
		encode(in, u, 4);
		len = koi8_from_utf8(out, sizeof(out), in);
		CHECK((len == 4) && !strcmp(out, "????"), "0x%lX %s gives %s",
		      (unsigned long)u, show(in, -1), show(out, -1));
	}

	/*
	 * Every valid character cut short after 1 to (its length - 1)
	 * bytes, at the end and before "A": one '?'
	 */
	for (u = 0x80; u <= 0x10FFFF; u++)
	{
		int n = utf8_len(u);

		if ((u >= 0xD800) && (u <= 0xDFFF)) continue;

		for (k = 1; k < n; k++)
		{
			encode(in, u, n);
			in[k] = '\0';
			len = koi8_from_utf8(out, sizeof(out), in);
			CHECK((len == 1) && !strcmp(out, "?"), "U+%04lX cut to %s "
			      "gives %s", (unsigned long)u, show(in, -1), show(out, -1));

			in[k] = 'A';
			in[k + 1] = '\0';
			len = koi8_from_utf8(out, sizeof(out), in);
			CHECK((len == 2) && !strcmp(out, "?A"), "U+%04lX cut to %s "
			      "gives %s", (unsigned long)u, show(in, -1), show(out, -1));
		}
	}
}


/*
 * The bytes that a conversion must not touch are set to this
 */
#define CANARY	0x5A

/*
 * koi8_from_utf8() into buffers of every size from 0 up: the start of
 * the result, terminated, nothing written at dst[size] and beyond
 */
static void test_from_utf8_size(void)
{
	/* A, ZHE (2 bytes), double horizontal (3), an emoji (4), a bad byte, z */
	static const char in[] = "A\xD0\x96\xE2\x95\x90\xF0\x9F\x98\x80\xFF" "z";
	static const char want[] = "A\xF6\xA0??z";
	const size_t full = sizeof(want) - 1;
	char buf[32];
	size_t size, len, i;

	for (size = 0; size <= full + 3; size++)
	{
		size_t keep = (size == 0) ? 0 : (size - 1 < full) ? size - 1 : full;

		memset(buf, CANARY, sizeof(buf));
		len = koi8_from_utf8(buf, size, in);
		CHECK(len == full, "size %lu: returns %lu, not %lu",
		      (unsigned long)size, (unsigned long)len, (unsigned long)full);

		if (size > 0)
		{
			CHECK(!memcmp(buf, want, keep) && (buf[keep] == '\0'),
			      "size %lu: gives %s", (unsigned long)size,
			      show(buf, (long)size));
		}

		for (i = size; i < sizeof(buf); i++)
		{
			CHECK((byte)buf[i] == CANARY, "size %lu: byte %lu written",
			      (unsigned long)size, (unsigned long)i);
		}
	}

	/* size 0: dst is not touched, it may be NULL */
	CHECK(koi8_from_utf8(NULL, 0, in) == full, "NULL, 0");
}


/*
 * koi8_to_utf8() into buffers of every size from 0 up: whole characters
 * only, terminated, nothing written at dst[size] and beyond, and what is
 * there is valid UTF-8
 */
static void test_to_utf8_size(void)
{
	/* A (1 byte in UTF-8), ZHE (2), double horizontal (3), z (1), a (2) */
	static const char in[] = "A\xF6\xA0z\xC1";
	static const char want[] = "A\xD0\x96\xE2\x95\x90z\xD0\xB0";

	/* The ends of the characters in want[] */
	static const size_t ends[] = { 0, 1, 3, 6, 7, 9 };
	const size_t full = sizeof(want) - 1;
	char buf[32], back[32];
	size_t size, len, i, keep;

	for (size = 0; size <= full + 3; size++)
	{
		/* The longest run of whole characters that fits before '\0' */
		keep = 0;
		for (i = 0; i < sizeof(ends) / sizeof(ends[0]); i++)
		{
			if ((size > 0) && (ends[i] <= size - 1)) keep = ends[i];
		}

		memset(buf, CANARY, sizeof(buf));
		len = koi8_to_utf8(buf, size, in);
		CHECK(len == full, "size %lu: returns %lu, not %lu",
		      (unsigned long)size, (unsigned long)len, (unsigned long)full);

		if (size > 0)
		{
			CHECK(!memcmp(buf, want, keep) && (buf[keep] == '\0'),
			      "size %lu: gives %s, expected %lu bytes",
			      (unsigned long)size, show(buf, (long)size),
			      (unsigned long)keep);

			/* No cut characters: it converts back to the start of in[] */
			koi8_from_utf8(back, sizeof(back), buf);
			CHECK(!strncmp(back, in, strlen(back)) && !strchr(back, '?'),
			      "size %lu: %s converts back to %s", (unsigned long)size,
			      show(buf, -1), show(back, -1));
		}

		for (i = size; i < sizeof(buf); i++)
		{
			CHECK((byte)buf[i] == CANARY, "size %lu: byte %lu written",
			      (unsigned long)size, (unsigned long)i);
		}
	}

	/* size 0: dst is not touched, it may be NULL */
	CHECK(koi8_to_utf8(NULL, 0, in) == full, "NULL, 0");

	/*
	 * After a character that does not fit, a shorter one that would fit
	 * is not written: with room for 3 bytes, the 3-byte double horizontal
	 * does not fit before '\0', and z after it must not be written either
	 */
	memset(buf, CANARY, sizeof(buf));
	len = koi8_to_utf8(buf, 3, "\xA0z");
	CHECK((len == 4) && (buf[0] == '\0') && ((byte)buf[1] == CANARY),
	      "a cut 3-byte character, then z: %s", show(buf, 3));
}


/*
 * koi8_from_utf8() in place: dst is src
 */
static void test_in_place(void)
{
	static const char in[] =
		"\xD0\x9F\xD1\x80\xD0\xBE\xD0\xB2\xD0\xB0\xD0\xBB\xD1\x8B "
		"\xE2\x80\x94 \xC2\xAB\xD0\x90\xD0\xBD\xD0\xB3\xD0\xB1\xD1\x8D"
		"\xD0\xBD\xD0\xB4\xC2\xBB\xE2\x82\xFF\xF0\x9F\x98\x80!";
	char sep[100], buf[100];
	size_t len, len2, size;

	len = koi8_from_utf8(sep, sizeof(sep), in);

	strcpy(buf, in);
	len2 = koi8_from_utf8(buf, sizeof(buf), buf);
	CHECK((len2 == len) && !strcmp(buf, sep), "in place: %s, not %s",
	      show(buf, -1), show(sep, -1));

	/* In place and cut */
	for (size = 1; size <= len + 1; size++)
	{
		strcpy(buf, in);
		len2 = koi8_from_utf8(buf, size, buf);
		CHECK((len2 == len) && (strlen(buf) == size - 1) &&
		      !strncmp(buf, sep, size - 1), "in place, size %lu: %s",
		      (unsigned long)size, show(buf, -1));
	}
}


/**** Main ****/

static const struct
{
	void (*func)(void);
	const char *name;
} tests[] =
{
	{ test_table_iconv, "koi8_to_ucs() and koi8_to_utf8() against iconv(3)" },
	{ test_round_trip, "all 256 bytes: KOI8-R -> UTF-8 -> KOI8-R" },
	{ test_reverse, "ucs_to_koi8() of every code point" },
	{ test_fallback, "ucs_to_koi8_fallback(): the replacements of decision 7" },
	{ test_case, "the case of the 33 Russian letters" },
	{ test_classes, "the classes and the case of all 256 bytes" },
	{ test_letter_index, "koi8_letter_index()" },
	{ test_valid_utf8, "koi8_from_utf8(): every valid character" },
	{ test_broken_utf8, "koi8_from_utf8(): bad UTF-8" },
	{ test_from_utf8_size, "koi8_from_utf8(): buffer sizes" },
	{ test_to_utf8_size, "koi8_to_utf8(): buffer sizes, whole characters" },
	{ test_in_place, "koi8_from_utf8(): in place" }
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
			printf("test_koi8: FAILED %2d. %s (%ld of %ld checks failed)\n",
			       i + 1, tests[i].name, test_failures, checks - before);
		}
		else
		{
			printf("test_koi8: ok     %2d. %s (%ld checks)\n", i + 1,
			       tests[i].name, checks - before);
		}
	}

	if (failed)
	{
		printf("test_koi8: FAIL: %d of %d tests failed (%ld of %ld checks)\n",
		       failed, n, failures, checks);
		return (1);
	}

	printf("test_koi8: OK: %d tests passed (%ld checks)\n", n, checks);
	return (0);
}
