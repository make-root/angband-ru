/* File: tests/unit/test_line.c */

/*
 * Unit tests of koi8_line_from_utf8() of src/z-koi8.c.  my_fgets() of
 * src/util.c reads every line of the text files of the game, which are
 * UTF-8, and this function makes it a line of the game's text, KOI8-R:
 * it skips a byte order mark, converts the characters, expands the tabs,
 * drops the characters that are not printable and refuses a line that
 * is too long.  Built with src/z-koi8.c and run by tests/unit/run.sh;
 * see "tests/unit/run.sh" in tests/README.md.
 *
 * This file is plain ASCII: every byte above 0x7F is written as a \x
 * escape (see test_koi8.c).
 *
 * Once a character is converted, the function must work as the old
 * my_fgets() did when the files were KOI8-R.  old_line() below is the
 * loop of that function (src/util.c before task T3.1), with the bytes of
 * a string in place of fgetc().  test_old_my_fgets() checks that a
 * KOI8-R line, converted to UTF-8 by koi8_to_utf8() (test_koi8 checks
 * that against iconv), gives what old_line() gives for the KOI8-R line
 * itself, with buffers of many sizes.
 */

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


/*
 * The n bytes at s (up to the '\0' if n is negative) as text with \x
 * escapes, for messages.  The result is in one of four buffers that are
 * used in turn, so a message can show up to four strings.  Long strings
 * are cut, with "..." after them.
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

/* The size of the buffer of my_fgets(): it takes at most 1024 bytes */
#define FGETS_SIZE	1024

/*
 * The results go into out[].  Before a call, the size bytes that the
 * function may write and CANARY_SPAN bytes after them are set to CANARY;
 * after it, those after must still be CANARY.
 */
#define CANARY	0x5A
#define CANARY_SPAN	16

static char out[FGETS_SIZE + CANARY_SPAN + 1];

/*
 * The length of the string in out[], or size if there is no '\0' in its
 * first size bytes
 */
static size_t out_len(size_t size)
{
	size_t i;

	for (i = 0; i < size; i++)
	{
		if (!out[i]) break;
	}

	return (i);
}

/*
 * koi8_line_from_utf8() of in into out[] with room for size bytes.
 * Check that nothing after them was written.  Return what it returned.
 */
static errr line_at(int line, const char *in, size_t size)
{
	errr ret;
	size_t i;

	memset(out, CANARY, size + CANARY_SPAN);
	ret = koi8_line_from_utf8(out, size, in);

	for (i = size; i < size + CANARY_SPAN; i++)
	{
		if ((byte)out[i] != CANARY)
		{
			check_at(line, FALSE, "%s, size %lu: byte %lu written",
			         show(in, -1), (unsigned long)size, (unsigned long)i);
			break;
		}
	}

	return (ret);
}

/*
 * Check that in, with room for size bytes, gives the return value ret and
 * the string want
 */
static void expect_at(int line, const char *in, size_t size, errr ret,
                      const char *want)
{
	errr got = line_at(line, in, size);
	size_t len = out_len(size);

	/* The messages only for a failure: show() takes time */
	if ((got == ret) && (len < size) && !strcmp(out, want))
	{
		check_at(line, TRUE, "");
		return;
	}

	check_at(line, FALSE, "%s, size %lu: returns %d and %s, not %d and %s",
	         show(in, -1), (unsigned long)size, got, show(out, (long)len),
	         ret, show(want, -1));
}

#define EXPECT(in, size, ret, want) \
	expect_at(__LINE__, (in), (size), (ret), (want))

/*
 * n copies of the string s, one after another, into buf; return buf
 */
static char *repeat(char *buf, const char *s, int n)
{
	size_t len = strlen(s);
	int i;

	for (i = 0; i < n; i++) memcpy(buf + i * len, s, len);
	buf[n * len] = '\0';

	return (buf);
}


/*
 * The old my_fgets() of src/util.c, before task T3.1, for one line: its
 * loop over the bytes of the KOI8-R line in (without the newline) in
 * place of fgetc(), with the end of in as the newline.  It is the same
 * code but for the names of the variables and the end of the file (which
 * my_fgets() handles before the line gets here).  It called a_isprint(),
 * which gives what koi8_isprint() gives since task T2.2, and TAB_COLUMNS
 * was 8.
 */
static errr old_line(char *buf, size_t n, const char *in)
{
	const byte *p = (const byte *)in;
	size_t i = 0;
	char *s = buf;
	size_t len;

	/* Paranoia */
	if (n <= 0) return (1);

	/* Leave a byte for terminating null */
	len = n - 1;

	/* While there's room left in the buffer */
	while (i < len)
	{
		int c = *p++;

		/* End of line */
		if (c == '\0')
		{
			/* Null terminate */
			*s = '\0';

			/* Success */
			return (0);
		}

		/* Expand a tab into spaces */
		if (c == '\t')
		{
			/* Next tab stop */
			size_t tabstop = ((i + 8) / 8) * 8;

			/* Bounds check */
			if (tabstop >= len) break;

			/* Convert it to spaces */
			while (i < tabstop)
			{
				*s++ = ' ';
				i++;
			}
		}

		/* Ignore non-printables */
		else if (koi8_isprint(c))
		{
			*s++ = (char)c;
			i++;
		}
	}

	/* Buffer overflow - return an empty string */
	buf[0] = '\0';

	/* Error */
	return (1);
}


/*
 * A small random number generator (xorshift), so that every run tests
 * the same lines
 */
static unsigned long rng_state = 2463534242UL;

static unsigned long rng(unsigned long n)
{
	rng_state ^= (rng_state << 13) & 0xFFFFFFFFUL;
	rng_state ^= rng_state >> 17;
	rng_state ^= (rng_state << 5) & 0xFFFFFFFFUL;

	return (rng_state % n);
}

/*
 * A random byte of a KOI8-R line: often letters, ASCII and tabs, now and
 * then the rest of KOI8-R, '\r', other control characters, any byte but
 * '\0' and '\n'
 */
static char random_byte(void)
{
	unsigned long r = rng(100);
	int c;

	if (r < 30) return ((char)(0xC0 + rng(64)));
	if (r < 55) return ((char)(0x20 + rng(95)));
	if (r < 70) return ('\t');
	if (r < 78) return (' ');
	if (r < 85) return ((char)(0x80 + rng(64)));
	if (r < 90) return ('\r');

	/* A control character, or anything */
	do
	{
		c = (r < 95) ? (int)rng(32) : (int)(1 + rng(255));
		if ((r < 95) && (c == 0)) c = 0x7F;
	}
	while ((c == 0) || (c == '\n'));

	return ((char)c);
}

/*
 * Check that the KOI8-R line koi8, converted to UTF-8, gives what
 * old_line() gives for koi8 itself, with room for size bytes
 */
static void same_as_old_at(int line, const char *koi8, size_t size)
{
	static char utf8[FGETS_SIZE * 2 * KOI8_UTF8_MAX + 1];
	static char want[FGETS_SIZE + 1];
	size_t ulen = koi8_to_utf8(utf8, sizeof(utf8), koi8);
	errr ret, got;
	size_t len;

	if (ulen >= sizeof(utf8))
	{
		check_at(line, FALSE, "test line too long: %lu bytes",
		         (unsigned long)ulen);
		return;
	}

	ret = old_line(want, size, koi8);
	got = line_at(line, utf8, size);
	len = out_len(size);

	/* The messages only for a failure: show() takes time */
	if ((got == ret) && ((size == 0) || ((len < size) && !strcmp(out, want))))
	{
		check_at(line, TRUE, "");
		return;
	}

	check_at(line, FALSE, "KOI8-R %s, size %lu: returns %d and %s, the old "
	         "my_fgets() %d and %s", show(koi8, -1), (unsigned long)size, got,
	         show(out, (long)len), ret, show(want, (size == 0) ? 0 : -1));
}

#define SAME_AS_OLD(koi8, size)	same_as_old_at(__LINE__, (koi8), (size))


/**** The tests ****/

/*
 * Lines without tabs or anything special: ASCII, Russian, the other
 * characters of KOI8-R
 */
static void test_plain(void)
{
	/* The empty line */
	EXPECT("", FGETS_SIZE, 0, "");

	/* ASCII */
	EXPECT("abc", FGETS_SIZE, 0, "abc");
	EXPECT("N:1:Floor ~ #", FGETS_SIZE, 0, "N:1:Floor ~ #");

	/* "Provaly Angbenda" (the title of the splash screen) */
	EXPECT("\xD0\x9F\xD1\x80\xD0\xBE\xD0\xB2\xD0\xB0\xD0\xBB\xD1\x8B "
	       "\xD0\x90\xD0\xBD\xD0\xB3\xD0\xB1\xD1\x8D\xD0\xBD\xD0\xB4\xD0\xB0",
	       FGETS_SIZE, 0,
	       "\xF0\xD2\xCF\xD7\xC1\xCC\xD9 \xE1\xCE\xC7\xC2\xDC\xCE\xC4\xC1");

	/* "Spravochnaya sistema Angband." (the first line of help.hlp) */
	EXPECT("\xD0\xA1\xD0\xBF\xD1\x80\xD0\xB0\xD0\xB2\xD0\xBE\xD1\x87\xD0\xBD"
	       "\xD0\xB0\xD1\x8F \xD1\x81\xD0\xB8\xD1\x81\xD1\x82\xD0\xB5\xD0\xBC"
	       "\xD0\xB0 Angband.", FGETS_SIZE, 0,
	       "\xF3\xD0\xD2\xC1\xD7\xCF\xDE\xCE\xC1\xD1 \xD3\xC9\xD3\xD4\xC5\xCD"
	       "\xC1 Angband.");

	/* io, IO */
	EXPECT("\xD1\x91\xD0\x81", FGETS_SIZE, 0, "\xA3\xB3");

	/*
	 * Box drawing (U+2550), medium shade (U+2592), degree sign, no-break
	 * space, copyright sign: printable in KOI8-R
	 */
	EXPECT("\xE2\x95\x90\xE2\x96\x92\xC2\xB0\xC2\xA0\xC2\xA9", FGETS_SIZE, 0,
	       "\xA0\x91\x9C\x9A\xBF");
}


/*
 * A byte order mark at the start of the line is skipped, and takes no
 * column
 */
static void test_bom(void)
{
	EXPECT("\xEF\xBB\xBF" "abc", FGETS_SIZE, 0, "abc");
	EXPECT("\xEF\xBB\xBF", FGETS_SIZE, 0, "");
	EXPECT("\xEF\xBB\xBF\xD0\xB0\xD0\xB1\xD0\xB2", FGETS_SIZE, 0,
	       "\xC1\xC2\xD7");

	/* The tab after it goes to column 8 */
	EXPECT("\xEF\xBB\xBF\tx", FGETS_SIZE, 0, "        x");

	/* It does not count for the length: 3 characters fit in 5 bytes */
	EXPECT("\xEF\xBB\xBF" "abc", 5, 0, "abc");
	EXPECT("\xEF\xBB\xBF" "abcd", 5, 1, "");

	/*
	 * Only one, at the start.  Elsewhere it is the character U+FEFF,
	 * which KOI8-R does not have: '?'.
	 */
	EXPECT("\xEF\xBB\xBF\xEF\xBB\xBF" "a", FGETS_SIZE, 0, "?a");
	EXPECT("a\xEF\xBB\xBF", FGETS_SIZE, 0, "a?");
	EXPECT(" \xEF\xBB\xBF" "a", FGETS_SIZE, 0, " ?a");

	/* Cut short, it is bad UTF-8: one '?' */
	EXPECT("\xEF\xBB" "a", FGETS_SIZE, 0, "?a");
	EXPECT("\xEF\xBB", FGETS_SIZE, 0, "?");
	EXPECT("\xEF", FGETS_SIZE, 0, "?");

	/* A UTF-16 byte order mark is not skipped: bad UTF-8 */
	EXPECT("\xFE\xFF" "a", FGETS_SIZE, 0, "??a");
}


/*
 * Tabs: spaces up to the next multiple of 8 characters of the result,
 * counted in KOI8-R (one byte each), not in bytes of UTF-8
 */
static void test_tabs(void)
{
	char in[64], want[64];
	int n;

	CHECK(KOI8_TAB_COLUMNS == 8, "KOI8_TAB_COLUMNS is %d, not 8",
	      KOI8_TAB_COLUMNS);

	EXPECT("\t", FGETS_SIZE, 0, "        ");
	EXPECT("\tx", FGETS_SIZE, 0, "        x");
	EXPECT("a\tb", FGETS_SIZE, 0, "a       b");
	EXPECT("1234567\tb", FGETS_SIZE, 0, "1234567 b");
	EXPECT("12345678\tb", FGETS_SIZE, 0, "12345678        b");
	EXPECT("\t\tx", FGETS_SIZE, 0, "                x");
	EXPECT("ab\t\tx", FGETS_SIZE, 0, "ab              x");

	/* After 0-16 ASCII characters */
	for (n = 0; n <= 16; n++)
	{
		repeat(in, "x", n);
		strcat(in, "\ty");
		repeat(want, "x", n);
		while (strlen(want) < (size_t)((n / 8 + 1) * 8)) strcat(want, " ");
		strcat(want, "y");
		EXPECT(in, FGETS_SIZE, 0, want);
	}

	/*
	 * "abv" in Russian: 3 characters, 6 bytes of UTF-8.  The tab goes to
	 * column 8 (5 spaces), not to byte 8 (2 spaces).
	 */
	EXPECT("\xD0\xB0\xD0\xB1\xD0\xB2\tx", FGETS_SIZE, 0,
	       "\xC1\xC2\xD7     x");

	/* 8 Russian letters, 16 bytes: the tab goes to column 16 */
	EXPECT("\xD0\xB0\xD0\xB1\xD0\xB2\xD0\xB3\xD0\xB4\xD0\xB5\xD0\xB6\xD0\xB7"
	       "\tx", FGETS_SIZE, 0, "\xC1\xC2\xD7\xC7\xC4\xC5\xD6\xDA        x");

	/* A 3-byte character (double horizontal, U+2550) is one column */
	EXPECT("\xE2\x95\x90\tx", FGETS_SIZE, 0, "\xA0       x");

	/* So is a character that is replaced: an emoji, a guillemet */
	EXPECT("\xF0\x9F\x98\x80\tx", FGETS_SIZE, 0, "?       x");
	EXPECT("\xC2\xAB\tx", FGETS_SIZE, 0, "\"       x");

	/* And so is every '?' of bad UTF-8 */
	EXPECT("\xFF\xFE\tx", FGETS_SIZE, 0, "??      x");
	EXPECT("\xE2\x82\tx", FGETS_SIZE, 0, "?       x");

	/* A character that is dropped takes no column */
	EXPECT("\r\x01\tx", FGETS_SIZE, 0, "        x");
	EXPECT("ab\r\tc", FGETS_SIZE, 0, "ab      c");

	/*
	 * A line of lib/help/faq.txt with Russian before both tabs:
	 * "Osobennost' oruzhiya<TAB>Uyazvimye monstry (bukvy)<TAB>Umnozhenie
	 * baz. urona".  18 characters, a tab to 24; 24 more, a tab to 56.
	 */
	EXPECT("\xD0\x9E\xD1\x81\xD0\xBE\xD0\xB1\xD0\xB5\xD0\xBD\xD0\xBD\xD0\xBE"
	       "\xD1\x81\xD1\x82\xD1\x8C \xD0\xBE\xD1\x80\xD1\x83\xD0\xB6\xD0\xB8"
	       "\xD1\x8F\t\xD0\xA3\xD1\x8F\xD0\xB7\xD0\xB2\xD0\xB8\xD0\xBC\xD1\x8B"
	       "\xD0\xB5 \xD0\xBC\xD0\xBE\xD0\xBD\xD1\x81\xD1\x82\xD1\x80\xD1\x8B "
	       "(\xD0\xB1\xD1\x83\xD0\xBA\xD0\xB2\xD1\x8B)\t\xD0\xA3\xD0\xBC\xD0\xBD"
	       "\xD0\xBE\xD0\xB6\xD0\xB5\xD0\xBD\xD0\xB8\xD0\xB5 \xD0\xB1\xD0\xB0"
	       "\xD0\xB7. \xD1\x83\xD1\x80\xD0\xBE\xD0\xBD\xD0\xB0", FGETS_SIZE, 0,
	       "\xEF\xD3\xCF\xC2\xC5\xCE\xCE\xCF\xD3\xD4\xD8 \xCF\xD2\xD5\xD6\xC9"
	       "\xD1      \xF5\xD1\xDA\xD7\xC9\xCD\xD9\xC5 \xCD\xCF\xCE\xD3\xD4\xD2"
	       "\xD9 (\xC2\xD5\xCB\xD7\xD9)        \xF5\xCD\xCE\xCF\xD6\xC5\xCE\xC9"
	       "\xC5 \xC2\xC1\xDA. \xD5\xD2\xCF\xCE\xC1");
}


/*
 * The characters that are not printable in KOI8-R are dropped: the
 * control characters 0x01-0x1F (but the tab) and 0x7F
 */
static void test_not_printable(void)
{
	char in[8];
	int c;

	/* '\r': a line of a file with "\r\n" at the ends of the lines */
	EXPECT("abc\r", FGETS_SIZE, 0, "abc");
	EXPECT("\r", FGETS_SIZE, 0, "");
	EXPECT("a\rb", FGETS_SIZE, 0, "ab");
	EXPECT("\xD0\xB0\r", FGETS_SIZE, 0, "\xC1");

	/* Every control character between two letters */
	for (c = 1; c < 0x80; c++)
	{
		if ((c >= 0x20) && (c < 0x7F)) continue;
		if (c == '\t') continue;

		in[0] = 'a';
		in[1] = (char)c;
		in[2] = 'b';
		in[3] = '\0';
		EXPECT(in, FGETS_SIZE, 0, "ab");
	}

	/* Escape, as in a colour sequence of a terminal */
	EXPECT("\x1B[1mx\x1B[0m", FGETS_SIZE, 0, "[1mx[0m");

	/*
	 * The C1 control characters U+0080-U+009F are not in KOI8-R (its bytes
	 * 0x80-0x9F are box drawing), so they become '?', as every character
	 * that KOI8-R does not have (decision 7)
	 */
	EXPECT("a\xC2\x80" "b\xC2\x85\xC2\x9F", FGETS_SIZE, 0, "a?b??");
}


/*
 * Characters that KOI8-R does not have: similar ones (decision 7) or '?';
 * bad UTF-8: one '?' for every maximal subpart, as koi8_from_utf8()
 */
static void test_replaced(void)
{
	/*
	 * << >> ,, `` '' (the double quotation marks), ` ' (the single ones),
	 * em dash, en dash, numero sign, euro sign, ellipsis
	 */
	EXPECT("\xC2\xAB\xC2\xBB\xE2\x80\x9E\xE2\x80\x9C\xE2\x80\x9D\xE2\x80\x98"
	       "\xE2\x80\x99\xE2\x80\x94\xE2\x80\x93\xE2\x84\x96\xE2\x82\xAC"
	       "\xE2\x80\xA6", FGETS_SIZE, 0, "\"\"\"\"\"''--N??");

	/* In a sentence: <<Test>> -- No 5 */
	EXPECT("\xC2\xAB\xD0\xA2\xD0\xB5\xD1\x81\xD1\x82\xC2\xBB \xE2\x80\x94 "
	       "\xE2\x84\x96 5", FGETS_SIZE, 0, "\"\xF4\xC5\xD3\xD4\" - N 5");

	/* Ukrainian letters, Latin with diacritics */
	EXPECT("\xD1\x96\xD1\x97\xD2\x91 \xC3\xA4", FGETS_SIZE, 0, "??? ?");

	/* Bad UTF-8 */
	EXPECT("A\x80\x80" "B", FGETS_SIZE, 0, "A??B");
	EXPECT("\xD0", FGETS_SIZE, 0, "?");
	EXPECT("\xE2\x82" "A", FGETS_SIZE, 0, "?A");
	EXPECT("\xC0\xAF", FGETS_SIZE, 0, "??");
	EXPECT("\xED\xA0\x80", FGETS_SIZE, 0, "???");
	EXPECT("\xD0\xB0\xFF\xD0\xB1", FGETS_SIZE, 0, "\xC1?\xC2");

	/*
	 * KOI8-R text read as UTF-8, as the files that the game still writes
	 * in KOI8-R will be until they are converted: every letter is a '?'.
	 * "Test" in KOI8-R.
	 */
	EXPECT("\xF4\xC5\xD3\xD4", FGETS_SIZE, 0, "????");
}


/*
 * The limit: a line is too long if it has size - 1 characters or more,
 * tabs expanded; then the result is "" and 1.  So the buffer of 1024
 * bytes of my_fgets() takes 1022 characters.
 */
static void test_too_long(void)
{
	static char in[FGETS_SIZE * 4 + 8], want[FGETS_SIZE + 8];
	size_t size;

	/* ASCII */
	EXPECT(repeat(in, "x", 1022), FGETS_SIZE, 0, repeat(want, "x", 1022));
	EXPECT(repeat(in, "x", 1023), FGETS_SIZE, 1, "");
	EXPECT(repeat(in, "x", 1024), FGETS_SIZE, 1, "");
	EXPECT(repeat(in, "x", 3000), FGETS_SIZE, 1, "");

	/* Russian letters: characters count, not bytes of UTF-8 */
	EXPECT(repeat(in, "\xD0\xB0", 1022), FGETS_SIZE, 0,
	       repeat(want, "\xC1", 1022));
	EXPECT(repeat(in, "\xD0\xB0", 1023), FGETS_SIZE, 1, "");
	EXPECT(repeat(in, "\xE2\x95\x90", 1022), FGETS_SIZE, 0,
	       repeat(want, "\xA0", 1022));
	EXPECT(repeat(in, "\xF0\x9F\x98\x80", 1022), FGETS_SIZE, 0,
	       repeat(want, "?", 1022));

	/* What is dropped does not count */
	repeat(in, "x", 1022);
	strcat(in, "\r");
	EXPECT(in, FGETS_SIZE, 0, repeat(want, "x", 1022));
	repeat(in, "\r", 3000);
	strcat(in, "x");
	EXPECT(in, FGETS_SIZE, 0, "x");

	/* A byte order mark does not count */
	strcpy(in, "\xEF\xBB\xBF");
	repeat(in + 3, "x", 1022);
	EXPECT(in, FGETS_SIZE, 0, repeat(want, "x", 1022));

	/*
	 * Tabs: the line is too long if the tab stop is size - 1 or more.
	 * 1015 characters and a tab: the stop is 1016.  1016 and a tab: the
	 * stop would be 1024.
	 */
	repeat(in, "x", 1015);
	strcat(in, "\t");
	repeat(want, "x", 1015);
	strcat(want, " ");
	EXPECT(in, FGETS_SIZE, 0, want);
	strcat(in, "123456");
	strcat(want, "123456");
	EXPECT(in, FGETS_SIZE, 0, want);
	strcat(in, "7");
	EXPECT(in, FGETS_SIZE, 1, "");
	repeat(in, "x", 1016);
	strcat(in, "\t");
	EXPECT(in, FGETS_SIZE, 1, "");

	/* 127 tabs give 1016 spaces; 128 would give 1024 */
	EXPECT(repeat(in, "\t", 127), FGETS_SIZE, 0, repeat(want, " ", 1016));
	EXPECT(repeat(in, "\t", 128), FGETS_SIZE, 1, "");

	/* Small buffers */
	EXPECT("", 1, 1, "");
	EXPECT("a", 1, 1, "");
	EXPECT("", 2, 0, "");
	EXPECT("a", 2, 1, "");
	EXPECT("\xD0\xB0", 3, 0, "\xC1");
	EXPECT("\xD0\xB0\xD0\xB1", 3, 1, "");
	EXPECT("12345678", 10, 0, "12345678");
	EXPECT("123456789", 10, 1, "");
	EXPECT("\t", 10, 0, "        ");
	EXPECT("a\t", 10, 0, "a       ");
	EXPECT("\ta", 10, 1, "");
	EXPECT("\t", 9, 1, "");

	/* size 0: nothing is written, dst may be NULL */
	CHECK(koi8_line_from_utf8(NULL, 0, "abc") == 1, "NULL, 0");

	/* Every size, for lines of 0-40 characters */
	for (size = 1; size <= 48; size++)
	{
		int n;

		for (n = 0; n <= 40; n++)
		{
			int fits = ((size_t)n + 2 <= size);

			EXPECT(repeat(in, "\xD0\xB6", n), size, fits ? 0 : 1,
			       fits ? repeat(want, "\xD6", n) : "");
		}
	}
}


/*
 * Every KOI8-R line, converted to UTF-8, gives what the old my_fgets()
 * gave for it: all lines of one and two bytes, random lines of up to 60
 * bytes with buffers of 0-64 bytes, and random lines of about 1024
 * characters with the buffer of my_fgets()
 */
static void test_old_my_fgets(void)
{
	static char koi8[FGETS_SIZE * 2];
	int b1, b2, i, n;
	size_t size;

	/* The empty line */
	for (size = 0; size <= 4; size++) SAME_AS_OLD("", size);
	SAME_AS_OLD("", FGETS_SIZE);

	/* One and two bytes, but '\n' */
	for (b1 = 1; b1 < 256; b1++)
	{
		if (b1 == '\n') continue;

		koi8[0] = (char)b1;
		koi8[1] = '\0';
		for (size = 0; size <= 10; size++) SAME_AS_OLD(koi8, size);
		SAME_AS_OLD(koi8, FGETS_SIZE);

		for (b2 = 1; b2 < 256; b2++)
		{
			if (b2 == '\n') continue;

			koi8[1] = (char)b2;
			koi8[2] = '\0';
			for (size = 1; size <= 4; size++) SAME_AS_OLD(koi8, size);
			SAME_AS_OLD(koi8, 10);
			SAME_AS_OLD(koi8, FGETS_SIZE);
		}
	}

	/* Random lines, all sizes up to 64 and the size of my_fgets() */
	for (i = 0; i < 20000; i++)
	{
		n = (int)rng(61);
		koi8[n] = '\0';
		while (n--) koi8[n] = random_byte();

		for (size = 0; size <= 64; size++) SAME_AS_OLD(koi8, size);
		SAME_AS_OLD(koi8, FGETS_SIZE);
	}

	/* Random lines about as long as the buffer of my_fgets() */
	for (i = 0; i < 2000; i++)
	{
		n = 900 + (int)rng(250);
		koi8[n] = '\0';
		while (n--) koi8[n] = random_byte();

		SAME_AS_OLD(koi8, FGETS_SIZE);
		SAME_AS_OLD(koi8, FGETS_SIZE - 1);
	}
}


/**** Main ****/

static const struct
{
	void (*func)(void);
	const char *name;
} tests[] =
{
	{ test_plain, "plain lines: ASCII, Russian, box drawing" },
	{ test_bom, "a byte order mark at the start is skipped" },
	{ test_tabs, "tabs: every 8 characters of KOI8-R, not bytes of UTF-8" },
	{ test_not_printable, "control characters are dropped, '\\r' too" },
	{ test_replaced, "characters that KOI8-R does not have, bad UTF-8" },
	{ test_too_long, "the limit: size - 2 characters, tabs expanded" },
	{ test_old_my_fgets, "KOI8-R lines through UTF-8: as the old my_fgets()" }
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
			printf("test_line: FAILED %2d. %s (%ld of %ld checks failed)\n",
			       i + 1, tests[i].name, test_failures, checks - before);
		}
		else
		{
			printf("test_line: ok     %2d. %s (%ld checks)\n", i + 1,
			       tests[i].name, checks - before);
		}
	}

	if (failed)
	{
		printf("test_line: FAIL: %d of %d tests failed (%ld of %ld checks)\n",
		       failed, n, failures, checks);
		return (1);
	}

	printf("test_line: OK: %d tests passed (%ld checks)\n", n, checks);
	return (0);
}
