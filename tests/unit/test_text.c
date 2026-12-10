/* File: tests/unit/test_text.c */

/*
 * Unit tests of the functions of src/z-koi8.c that write text files in
 * UTF-8: text_fprintf(), text_vfprintf(), text_fputs() and text_fputc().
 * They are fprintf(), vfprintf(), fputs() and fputc() for the game's
 * text, which is KOI8-R, and write it to the file in UTF-8, which
 * my_fgets() of src/util.c reads back.  Built with src/z-koi8.c and run
 * by tests/unit/run.sh; see "tests/unit/run.sh" in tests/README.md.
 *
 * This file is plain ASCII: every byte above 0x7F is written as a \x
 * escape (see test_koi8.c).
 *
 * The functions write a file in the current directory (tests/unit/run.sh
 * runs the program in its temporary directory), which is then read back
 * and compared byte by byte with the UTF-8 expected.  For some strings
 * the expected bytes are written out here; for the others utf8_of()
 * below makes them from koi8_to_ucs() (test_koi8 checks that table
 * against iconv) and the UTF-8 rules, not with koi8_to_utf8(), which
 * the functions use.
 */

#include "z-koi8.h"


/* The file that the functions write, and the one that fprintf() writes */
#define OUT_FILE	"test_text.out"
#define REF_FILE	"test_text.ref"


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
	KOI8_FORMAT_PRINTF(3, 4);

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

/* Room for the longest file of the tests */
#define FILE_MAX	(1024L * 1024L)

/* The file read back, the bytes expected, test text in KOI8-R */
static char got[FILE_MAX + 1];
static char want[FILE_MAX + 1];
static char text[FILE_MAX + 1];


/*
 * The UTF-8 of the n bytes of KOI8-R text at koi8 into out; return its
 * length.  Every byte is its character, koi8_to_ucs(), in UTF-8; all
 * these characters are below U+10000, so they take 1 to 3 bytes.
 */
static size_t utf8_of(char *out, const char *koi8, size_t n)
{
	size_t len = 0;
	size_t i;

	for (i = 0; i < n; i++)
	{
		u32b u = koi8_to_ucs((byte)koi8[i]);

		if (u < 0x80)
		{
			out[len++] = (char)u;
		}
		else if (u < 0x800)
		{
			out[len++] = (char)(0xC0 | (u >> 6));
			out[len++] = (char)(0x80 | (u & 0x3F));
		}
		else
		{
			out[len++] = (char)(0xE0 | (u >> 12));
			out[len++] = (char)(0x80 | ((u >> 6) & 0x3F));
			out[len++] = (char)(0x80 | (u & 0x3F));
		}
	}

	return (len);
}

/*
 * The number of characters in the n bytes of UTF-8 at s: the bytes that
 * are not continuation bytes (0x80-0xBF)
 */
static size_t utf8_chars(const char *s, size_t n)
{
	size_t chars = 0;
	size_t i;

	for (i = 0; i < n; i++)
	{
		if (((byte)s[i] & 0xC0) != 0x80) chars++;
	}

	return (chars);
}

/*
 * n copies of the string s, one after another, into buf; return buf
 */
static char *repeat(char *buf, const char *s, long n)
{
	size_t len = strlen(s);
	long i;

	for (i = 0; i < n; i++) memcpy(buf + i * len, s, len);
	buf[n * len] = '\0';

	return (buf);
}

/*
 * n bytes of KOI8-R text into buf, and a '\0': the bytes 0x01-0xFF over
 * and over, so every character but '\0' is there, in 1, 2 and 3 bytes of
 * UTF-8.  Return buf.
 */
static char *all_bytes(char *buf, long n)
{
	long i;

	for (i = 0; i < n; i++) buf[i] = (char)(1 + i % 255);
	buf[n] = '\0';

	return (buf);
}


/*
 * Read the file name into buf, which has room for max bytes.  Return the
 * length, or -1 if the file cannot be read or is longer.
 */
static long read_file(const char *name, char *buf, long max)
{
	FILE *fp = fopen(name, "rb");
	long len;

	if (!fp) return (-1);

	len = (long)fread(buf, 1, (size_t)max, fp);
	if (ferror(fp) || (getc(fp) != EOF)) len = -1;

	fclose(fp);

	return (len);
}

/*
 * Open the file name for writing, as the game opens a text file
 */
static FILE *open_out(const char *name)
{
	FILE *fp = fopen(name, "w");

	if (!fp)
	{
		printf("test_text: cannot open %s for writing\n", name);
		exit(2);
	}

	return (fp);
}

/*
 * Close fp, the stream of OUT_FILE, and check that the file holds the n
 * bytes at w, with what for the message
 */
static void close_expect_at(int line, FILE *fp, const char *w, long n,
                            const char *what)
{
	long len;

	if (fclose(fp))
	{
		check_at(line, FALSE, "%s: fclose() failed", what);
		return;
	}

	len = read_file(OUT_FILE, got, FILE_MAX);

	/* The messages only for a failure: show() takes time */
	if ((len == n) && !memcmp(got, w, (size_t)n))
	{
		check_at(line, TRUE, " ");
		return;
	}

	check_at(line, FALSE, "%s: the file has %ld bytes %s, not %ld bytes %s",
	         what, len, show(got, (len < 0) ? 0 : len), n, show(w, n));
}

#define CLOSE_EXPECT(fp, w, n, what) \
	close_expect_at(__LINE__, (fp), (w), (n), (what))


/*
 * text_vfprintf() of fmt and the arguments into a new OUT_FILE; check that
 * it returns the length of w and that the file holds w
 */
static void expect_fprintf_at(int line, const char *w, const char *fmt, ...)
	KOI8_FORMAT_PRINTF(3, 4);

static void expect_fprintf_at(int line, const char *w, const char *fmt, ...)
{
	FILE *fp = open_out(OUT_FILE);
	va_list vp;
	int ret;

	va_start(vp, fmt);
	ret = text_vfprintf(fp, fmt, vp);
	va_end(vp);

	check_at(line, ret == (int)strlen(w), "format %s: returns %d, not %d",
	         show(fmt, -1), ret, (int)strlen(w));
	close_expect_at(line, fp, w, (long)strlen(w), show(fmt, -1));
}

#define EXPECT_FPRINTF(w, ...)	expect_fprintf_at(__LINE__, (w), __VA_ARGS__)


/*
 * text_vfprintf() into OUT_FILE and vfprintf() into REF_FILE, with the
 * same format and arguments: check that they return the same and write
 * the same bytes
 */
static void same_as_fprintf_at(int line, const char *fmt, ...)
	KOI8_FORMAT_PRINTF(2, 3);

static void same_as_fprintf_at(int line, const char *fmt, ...)
{
	FILE *fp = open_out(OUT_FILE);
	FILE *ref = open_out(REF_FILE);
	va_list vp, vq;
	int ret, ref_ret;
	long len;

	va_start(vp, fmt);
	va_copy(vq, vp);
	ret = text_vfprintf(fp, fmt, vp);
	ref_ret = vfprintf(ref, fmt, vq);
	va_end(vq);
	va_end(vp);

	fclose(ref);
	len = read_file(REF_FILE, want, FILE_MAX);

	check_at(line, ret == ref_ret, "format %s: returns %d, fprintf() %d",
	         show(fmt, -1), ret, ref_ret);
	close_expect_at(line, fp, want, len, show(fmt, -1));
}

#define SAME_AS_FPRINTF(...)	same_as_fprintf_at(__LINE__, __VA_ARGS__)


/**** The tests ****/

/*
 * Some characters in KOI8-R and in UTF-8, written out
 */
static const struct
{
	int koi8;
	const char *utf8;
	const char *name;
} known[] =
{
	{ 'A', "A", "A" },
	{ '~', "~", "tilde" },
	{ 0xC1, "\xD0\xB0", "small a" },
	{ 0xE1, "\xD0\x90", "capital A" },
	{ 0xC0, "\xD1\x8E", "small yu" },
	{ 0xFF, "\xD0\xAA", "capital hard sign" },
	{ 0xA3, "\xD1\x91", "small io" },
	{ 0xB3, "\xD0\x81", "capital IO" },
	{ 0x80, "\xE2\x94\x80", "box drawings light horizontal" },
	{ 0xA0, "\xE2\x95\x90", "box drawings double horizontal" },
	{ 0x91, "\xE2\x96\x92", "medium shade (the walls of font-gcu.prf)" },
	{ 0x8D, "\xE2\x96\x88", "full block" },
	{ 0x9A, "\xC2\xA0", "no-break space" },
	{ 0x9C, "\xC2\xB0", "degree sign" },
	{ 0x9F, "\xC3\xB7", "division sign" },
	{ 0xBF, "\xC2\xA9", "copyright sign" }
};

#define KNOWN_N	((int)(sizeof(known) / sizeof(known[0])))


/*
 * text_fputc(): one KOI8-R byte, its character in UTF-8; the result is
 * the byte, also for a signed char
 */
static void test_fputc(void)
{
	FILE *fp;
	char all[256];
	long len;
	int i, c, ret;

	/* The characters written out */
	for (i = 0; i < KNOWN_N; i++)
	{
		c = known[i].koi8;

		fp = open_out(OUT_FILE);
		ret = text_fputc(c, fp);
		CHECK(ret == c, "%s: returns %d, not %d", known[i].name, ret, c);
		CLOSE_EXPECT(fp, known[i].utf8, (long)strlen(known[i].utf8),
		             known[i].name);

		/* The same byte as a char, which may be negative */
		fp = open_out(OUT_FILE);
		ret = text_fputc((char)c, fp);
		CHECK(ret == c, "%s as a char: returns %d, not %d", known[i].name,
		      ret, c);
		CLOSE_EXPECT(fp, known[i].utf8, (long)strlen(known[i].utf8),
		             known[i].name);
	}

	/* All 256 bytes in a row, '\0' among them, as fputc() writes it */
	fp = open_out(OUT_FILE);
	for (c = 0; c < 256; c++)
	{
		all[c] = (char)c;
		ret = text_fputc(c, fp);
		CHECK(ret == c, "byte 0x%02X: returns %d", c, ret);
	}
	len = (long)utf8_of(want, all, 256);
	CLOSE_EXPECT(fp, want, len, "all 256 bytes");
	CHECK(len == 128 + 72 * 2 + 56 * 3, "%ld bytes of UTF-8 for 256 bytes",
	      len);

	/* And as chars */
	fp = open_out(OUT_FILE);
	for (c = 0; c < 256; c++)
	{
		ret = text_fputc((char)c, fp);
		CHECK(ret == c, "byte 0x%02X as a char: returns %d", c, ret);
	}
	CLOSE_EXPECT(fp, want, len, "all 256 bytes as chars");
}


/*
 * text_fputs(): strings of KOI8-R in UTF-8, ASCII as it is
 */
static void test_fputs(void)
{
	FILE *fp;
	long len;
	int i;

	static const struct
	{
		const char *koi8;
		const char *utf8;
		const char *name;
	} strings[] =
	{
		{ "", "", "the empty string" },
		{ "abc", "abc", "ASCII" },

		/* Control characters too: the functions write what they get */
		{ "N:1:Floor ~ #\t[1]\r", "N:1:Floor ~ #\t[1]\r", "ASCII, tab, CR" },

		/* "Svitok Slova Vozvrashcheniya" (Scroll of Word of Recall) */
		{ "\xF3\xD7\xC9\xD4\xCF\xCB \xF3\xCC\xCF\xD7\xC1 \xF7\xCF\xDA\xD7\xD2"
		  "\xC1\xDD\xC5\xCE\xC9\xD1",
		  "\xD0\xA1\xD0\xB2\xD0\xB8\xD1\x82\xD0\xBE\xD0\xBA \xD0\xA1\xD0\xBB"
		  "\xD0\xBE\xD0\xB2\xD0\xB0 \xD0\x92\xD0\xBE\xD0\xB7\xD0\xB2\xD1\x80"
		  "\xD0\xB0\xD1\x89\xD0\xB5\xD0\xBD\xD0\xB8\xD1\x8F",
		  "Russian" },

		/* io, IO */
		{ "\xA3\xB3", "\xD1\x91\xD0\x81", "io, IO" },

		/* Box drawing, shades, blocks */
		{ "\xA5\xA0\xA8\xA1\xAB\xAE\x90\x91\x92\x8D\x80\x81\x82\x83",
		  "\xE2\x95\x94\xE2\x95\x90\xE2\x95\x97\xE2\x95\x91\xE2\x95\x9A"
		  "\xE2\x95\x9D\xE2\x96\x91\xE2\x96\x92\xE2\x96\x93\xE2\x96\x88"
		  "\xE2\x94\x80\xE2\x94\x82\xE2\x94\x8C\xE2\x94\x90",
		  "box drawing" },

		/* No-break space, copyright, division, degree, superscript two,
		 * middle dot */
		{ "\x9A\xBF\x9F\x9C\x9D\x9E",
		  "\xC2\xA0\xC2\xA9\xC3\xB7\xC2\xB0\xC2\xB2\xC2\xB7", "signs" }
	};

	for (i = 0; i < (int)(sizeof(strings) / sizeof(strings[0])); i++)
	{
		int ret;

		fp = open_out(OUT_FILE);
		ret = text_fputs(strings[i].koi8, fp);
		CHECK(ret >= 0, "%s: returns %d", strings[i].name, ret);
		CLOSE_EXPECT(fp, strings[i].utf8, (long)strlen(strings[i].utf8),
		             strings[i].name);
	}

	/* The bytes 0x01-0xFF in one string */
	all_bytes(text, 255);
	len = (long)utf8_of(want, text, 255);
	fp = open_out(OUT_FILE);
	CHECK(text_fputs(text, fp) >= 0, "bytes 0x01-0xFF: returns EOF");
	CLOSE_EXPECT(fp, want, len, "bytes 0x01-0xFF");

	/* Several calls into one file, with text_fputc() and text_fprintf() */
	fp = open_out(OUT_FILE);
	CHECK(text_fputs("\xC1\xC2", fp) >= 0, "returns EOF");
	CHECK(text_fputc(' ', fp) == ' ', "returns EOF");
	CHECK(text_fputs("", fp) >= 0, "returns EOF");
	CHECK(text_fprintf(fp, "%d", 42) == 2, "returns not 2");
	CHECK(text_fputc(0xD7, fp) == 0xD7, "returns not 0xD7");
	CHECK(text_fputs("\n", fp) >= 0, "returns EOF");
	CLOSE_EXPECT(fp, "\xD0\xB0\xD0\xB1 42\xD0\xB2\n", 10, "several calls");
}


/*
 * text_fprintf(): the conversions of fprintf(), in UTF-8; the result is
 * the number of bytes written
 */
static void test_fprintf(void)
{
	FILE *fp;
	int ret;

	EXPECT_FPRINTF("", "%s", "");
	EXPECT_FPRINTF("abc", "abc");
	EXPECT_FPRINTF("100%", "%d%%", 100);

	/* Russian in the format and in the arguments */
	EXPECT_FPRINTF("\xD0\xB0\xD0\xB1\xD0\xB2", "\xC1\xC2\xD7");
	EXPECT_FPRINTF("\xD0\xB0=1, \xD1\x91=\xD0\x81", "\xC1=%d, %s=%c", 1,
	               "\xA3", 0xB3);
	EXPECT_FPRINTF("\xD0\x9C\xD0\xB0\xD0\xB3: 15 \xD1\x83\xD1\x80.\n",
	               "%s: %d %s.\n", "\xED\xC1\xC7", 15, "\xD5\xD2");

	/* "%c" of every byte but '\0' */
	{
		int c;

		for (c = 1; c < 256; c++)
		{
			char koi8[2];
			char w[4];
			size_t n;

			koi8[0] = (char)c;
			koi8[1] = '\0';
			n = utf8_of(w, koi8, 1);
			w[n] = '\0';
			EXPECT_FPRINTF(w, "%c", c);
		}
	}

	/* text_fprintf() itself, not through text_vfprintf() of the helper */
	fp = open_out(OUT_FILE);
	ret = text_fprintf(fp, "%s %d\n", "\xE6\xC9\xC1\xCC", 1);
	CHECK(ret == 11, "returns %d, not 11", ret);
	CLOSE_EXPECT(fp, "\xD0\xA4\xD0\xB8\xD0\xB0\xD0\xBB 1\n", 11, "Fial 1");

	/* A '\0' from "%c" is written, as by fprintf() */
	SAME_AS_FPRINTF("a%cb", 0);
	fp = open_out(OUT_FILE);
	ret = text_fprintf(fp, "%c%s%c%c", 0, "\xC1", 0, 0xC2);
	CHECK(ret == 6, "returns %d, not 6", ret);
	CLOSE_EXPECT(fp, "\0\xD0\xB0\0\xD0\xB1", 6, "'\\0' among letters");

	/* ASCII: just as fprintf() */
	SAME_AS_FPRINTF("plain text\n");
	SAME_AS_FPRINTF("%d %i %u %ld %lu %hd", -12, 345, 678U, -9L, 10UL,
	                (short)-11);
	SAME_AS_FPRINTF("[%5d|%-5d|%05d|%+d|% d|%*d|%-*d]", 42, 42, 42, 42, 42,
	                7, -42, 7, -42);
	SAME_AS_FPRINTF("%x %X %o %#x %#o", 255U, 255U, 8U, 255U, 8U);
	SAME_AS_FPRINTF("%5.2f %e %g %.0f", 3.14159, 1234.5, 0.0001, 2.5);
	SAME_AS_FPRINTF("[%s|%10s|%-10s|%.2s|%*.*s]", "abc", "abc", "abc",
	                "abc", 6, 1, "abc");
	SAME_AS_FPRINTF("%c%c%c", 'x', 'y', 'z');
	SAME_AS_FPRINTF("%%%s%%", "50");
	SAME_AS_FPRINTF("%s", "");
	SAME_AS_FPRINTF("Y:%s\nX:%s\n\n", "rogue_like_commands", "quick_messages");
	SAME_AS_FPRINTF("R:%d:0x%02X:0x%02X\n\n", 12, 0x8B, 0x23);
}


/*
 * Widths and precisions count bytes of KOI8-R, that is characters: the
 * columns are those of the KOI8-R text, though the line has more bytes
 */
static void test_columns(void)
{
	static const char *strings[] =
	{
		"",
		"x",
		"abcdefgh",

		/* io, zhe */
		"\xA3\xD6",

		/* "Zhalkaya koshka" (a scrawny cat), 12 characters */
		"\xF6\xC1\xCC\xCB\xC1\xD1 \xCB\xCF\xDB\xCB\xC1",

		/* "Klyk, pyos Fermera Meggota" (Fang, Farmer Maggot's Dog), with
		 * io: 25 characters */
		"\xEB\xCC\xD9\xCB, \xD0\xA3\xD3 \xE6\xC5\xD2\xCD\xC5\xD2\xC1 \xED\xDC"
		"\xC7\xC7\xCF\xD4\xC1",

		/* Box drawing, 3 bytes each in UTF-8 */
		"\xA5\xA0\xA8\xA1\xAB\xAE\x90\x91\x92\x8D\x80\x81\x82\x83",

		/* Mixed */
		"a\xC1" "b\x9A\xA3-\x91" "1"
	};

	char koi8[256];
	int i, w, p;

	/* The line of do_cmd_knowledge_uniques(): " : " after 35 characters */
	EXPECT_FPRINTF("     \xD0\x9A\xD0\xBB\xD1\x8B\xD0\xBA, \xD0\xBF\xD1\x91\xD1\x81"
	               " \xD0\xA4\xD0\xB5\xD1\x80\xD0\xBC\xD0\xB5\xD1\x80\xD0\xB0"
	               " \xD0\x9C\xD1\x8D\xD0\xB3\xD0\xB3\xD0\xBE\xD1\x82\xD0\xB0"
	               "      : \xD0\xB6\xD0\xB8\xD0\xB2\n",
	               "     %-30s : %s\n", strings[5], "\xD6\xC9\xD7");

	/* The line of do_cmd_knowledge_kills(): 40 characters, then the count */
	EXPECT_FPRINTF("     \xD0\x96\xD0\xB0\xD0\xBB\xD0\xBA\xD0\xB0\xD1\x8F "
	               "\xD0\xBA\xD0\xBE\xD1\x88\xD0\xBA\xD0\xB0"
	               "                            "
	               "      3\n",
	               "     %-40s  %5d\n", strings[4], 3);

	/* %-6s and %6s of 2 letters: 4 spaces, not 2 */
	EXPECT_FPRINTF("\xD1\x91\xD0\xB6    |", "%-6s|", strings[3]);
	EXPECT_FPRINTF("    \xD1\x91\xD0\xB6|", "%6s|", strings[3]);

	/* %.3s of 5 letters: 3 letters, 6 bytes; no character is cut */
	EXPECT_FPRINTF("\xD0\xB0\xD0\xB1\xD0\xB2|", "%.3s|", "\xC1\xC2\xD7\xC7\xC4");

	/* Every string with every width and precision up to 45 */
	for (i = 0; i < (int)(sizeof(strings) / sizeof(strings[0])); i++)
	{
		int len = (int)strlen(strings[i]);

		for (w = 0; w <= 45; w++)
		{
			FILE *fp;
			int n, ret;
			long ulen;

			/* Left-justified */
			n = snprintf(koi8, sizeof(koi8), "%-*s|", w, strings[i]);
			ulen = (long)utf8_of(want, koi8, (size_t)n);
			fp = open_out(OUT_FILE);
			ret = text_fprintf(fp, "%-*s|", w, strings[i]);
			CHECK(ret == ulen, "%%-%ds of %s: returns %d, not %ld", w,
			      show(strings[i], -1), ret, ulen);
			CLOSE_EXPECT(fp, want, ulen, "%-*s|");
			CHECK(utf8_chars(got, (size_t)ulen) ==
			      (size_t)(((w > len) ? w : len) + 1),
			      "%%-%ds of %s: %lu characters", w, show(strings[i], -1),
			      (unsigned long)utf8_chars(got, (size_t)ulen));

			/* Right-justified */
			n = snprintf(koi8, sizeof(koi8), "%*s|", w, strings[i]);
			ulen = (long)utf8_of(want, koi8, (size_t)n);
			fp = open_out(OUT_FILE);
			ret = text_fprintf(fp, "%*s|", w, strings[i]);
			CHECK(ret == ulen, "%%%ds of %s: returns %d, not %ld", w,
			      show(strings[i], -1), ret, ulen);
			CLOSE_EXPECT(fp, want, ulen, "%*s|");
			CHECK(utf8_chars(got, (size_t)ulen) ==
			      (size_t)(((w > len) ? w : len) + 1),
			      "%%%ds of %s: %lu characters", w, show(strings[i], -1),
			      (unsigned long)utf8_chars(got, (size_t)ulen));

			/* Precision */
			p = w;
			n = snprintf(koi8, sizeof(koi8), "%.*s|", p, strings[i]);
			ulen = (long)utf8_of(want, koi8, (size_t)n);
			fp = open_out(OUT_FILE);
			ret = text_fprintf(fp, "%.*s|", p, strings[i]);
			CHECK(ret == ulen, "%%.%ds of %s: returns %d, not %ld", p,
			      show(strings[i], -1), ret, ulen);
			CLOSE_EXPECT(fp, want, ulen, "%.*s|");
			CHECK(utf8_chars(got, (size_t)ulen) ==
			      (size_t)(((p < len) ? p : len) + 1),
			      "%%.%ds of %s: %lu characters", p, show(strings[i], -1),
			      (unsigned long)utf8_chars(got, (size_t)ulen));
		}
	}
}


/*
 * Results longer than the buffer of text_vfprintf() are written whole:
 * no limit, no cut.  The lengths are around the size of the pieces that
 * are converted at a time (256 bytes) and of the buffer (1024 bytes), and
 * far above them.
 */
static void test_long(void)
{
	static const long lengths[] =
	{
		0, 1, 255, 256, 257, 511, 512, 513, 1000, 1022, 1023, 1024, 1025,
		1026, 2047, 2048, 2049, 4095, 4096, 4097, 5000, 100000
	};

	static char fmt[8192 + 16];
	int i;

	for (i = 0; i < (int)(sizeof(lengths) / sizeof(lengths[0])); i++)
	{
		long n = lengths[i];
		long ulen;
		FILE *fp;
		int ret;

		all_bytes(text, n);
		ulen = (long)utf8_of(want, text, (size_t)n);

		/* "%s" */
		fp = open_out(OUT_FILE);
		ret = text_fprintf(fp, "%s", text);
		CHECK(ret == ulen, "%ld bytes, %%s: returns %d, not %ld", n, ret,
		      ulen);
		CLOSE_EXPECT(fp, want, ulen, "%s");

		/* text_fputs() */
		fp = open_out(OUT_FILE);
		ret = text_fputs(text, fp);
		CHECK(ret >= 0, "%ld bytes, text_fputs(): returns %d", n, ret);
		CLOSE_EXPECT(fp, want, ulen, "text_fputs()");

		/* "[%s]" */
		memmove(want + 1, want, (size_t)ulen);
		want[0] = '[';
		want[ulen + 1] = ']';
		fp = open_out(OUT_FILE);
		ret = text_fprintf(fp, "[%s]", text);
		CHECK(ret == ulen + 2, "%ld bytes, [%%s]: returns %d, not %ld", n,
		      ret, ulen + 2);
		CLOSE_EXPECT(fp, want, ulen + 2, "[%s]");

		/* "%s%s" */
		ulen = (long)utf8_of(want, text, (size_t)n);
		memcpy(want + ulen, want, (size_t)ulen);
		fp = open_out(OUT_FILE);
		ret = text_fprintf(fp, "%s%s", text, text);
		CHECK(ret == 2 * ulen, "%ld bytes, %%s%%s: returns %d, not %ld", n,
		      ret, 2 * ulen);
		CLOSE_EXPECT(fp, want, 2 * ulen, "%s%s");

		/* "%-*s|": a letter and n - 1 spaces (n at least 1) */
		if (n)
		{
			want[0] = '\xD0';
			want[1] = '\xB0';
			memset(want + 2, ' ', (size_t)(n - 1));
			want[n + 1] = '|';
			fp = open_out(OUT_FILE);
			ret = text_fprintf(fp, "%-*s|", (int)n, "\xC1");
			CHECK(ret == n + 2, "%ld bytes, %%-*s: returns %d, not %ld", n,
			      ret, n + 2);
			CLOSE_EXPECT(fp, want, n + 2, "%-*s|");
		}

		/*
		 * A long format, as the game's are, KOI8-R: n / 2 letters a, the
		 * number, n / 2 letters zhe (up to the size of fmt)
		 */
		if (n <= 8192)
		{
			long half = n / 2;
			long w;

			repeat(fmt, "\xC1", half);
			strcat(fmt, "%d");
			repeat(fmt + half + 2, "\xD6", half);
			repeat(want, "\xD0\xB0", half);
			w = 2 * half;
			want[w++] = '7';
			repeat(want + w, "\xD0\xB6", half);
			w += 2 * half;
			fp = open_out(OUT_FILE);
			ret = text_fprintf(fp, fmt, 7);
			CHECK(ret == w, "%ld letters in the format: returns %d, not %ld",
			      n, ret, w);
			CLOSE_EXPECT(fp, want, w, "long format");
		}
	}

	/* 5000 characters, Russian and box drawing, with a '\0' in the middle */
	repeat(text, "\xF3\xD7\xC9\xD4\xCF\xCB \xA3\xB3\x91", 500);
	{
		long ulen = (long)utf8_of(want, text, 5000);
		FILE *fp;
		int ret;

		CHECK(strlen(text) == 5000, "%lu characters, not 5000",
		      (unsigned long)strlen(text));
		want[ulen] = '\0';
		memcpy(want + ulen + 1, want, (size_t)ulen);
		fp = open_out(OUT_FILE);
		ret = text_fprintf(fp, "%s%c%s", text, 0, text);
		CHECK(ret == 2 * ulen + 1, "5000 characters, a '\\0', 5000 more: "
		      "returns %d, not %ld", ret, 2 * ulen + 1);
		CLOSE_EXPECT(fp, want, 2 * ulen + 1, "5000 + 1 + 5000 characters");
	}
}


/*
 * text_vfprintf() with a va_list of its own
 */
static int my_printf(FILE *fp, const char *fmt, ...) KOI8_FORMAT_PRINTF(2, 3);

static int my_printf(FILE *fp, const char *fmt, ...)
{
	va_list vp;
	int ret;

	va_start(vp, fmt);
	ret = text_vfprintf(fp, fmt, vp);
	va_end(vp);

	return (ret);
}

static void test_vfprintf(void)
{
	FILE *fp;
	int ret;

	fp = open_out(OUT_FILE);
	ret = my_printf(fp, "%s=%d;", "\xC1", 1);
	CHECK(ret == 5, "returns %d, not 5", ret);
	ret = my_printf(fp, "%s", all_bytes(text, 3000));
	CHECK(ret == (int)utf8_of(want + 5, text, 3000), "returns %d", ret);
	memcpy(want, "\xD0\xB0=1;", 5);
	CLOSE_EXPECT(fp, want, 5 + (long)utf8_of(want + 5, text, 3000),
	             "two calls");
}


/*
 * The way back: my_fgets() makes every line of a file that the functions
 * wrote into the same KOI8-R line again, through koi8_line_from_utf8().
 * remove_old_dump() of cmd4.c copies the lines of a pref file so twice.
 * Lines of printable characters of KOI8-R, without tabs (my_fgets()
 * expands them), up to the 1022 characters that my_fgets() takes.
 */

/* The buffer of my_fgets() */
#define FGETS_SIZE	1024

/* The lines of the test */
#define ROUND_LINES	300

static char round_lines[ROUND_LINES][FGETS_SIZE];

/*
 * Read the lines of OUT_FILE as my_fgets() does, compare them with
 * round_lines[], and write them to REF_FILE as remove_old_dump() does
 */
static void read_back_at(int line, const char *what)
{
	static char raw[FGETS_SIZE * 4 + 2];
	static char koi8[FGETS_SIZE];
	FILE *in = fopen(OUT_FILE, "r");
	FILE *out = open_out(REF_FILE);
	int i;

	if (!in)
	{
		check_at(line, FALSE, "%s: cannot read %s", what, OUT_FILE);
		fclose(out);
		return;
	}

	for (i = 0; i < ROUND_LINES; i++)
	{
		size_t len;

		if (!fgets(raw, sizeof(raw), in))
		{
			check_at(line, FALSE, "%s: %d lines, not %d", what, i,
			         ROUND_LINES);
			break;
		}

		/* Without the newline */
		len = strlen(raw);
		if (len && (raw[len - 1] == '\n')) raw[--len] = '\0';

		check_at(line, koi8_line_from_utf8(koi8, sizeof(koi8), raw) == 0,
		         "%s, line %d: too long", what, i + 1);
		check_at(line, !strcmp(koi8, round_lines[i]),
		         "%s, line %d: %s, not %s", what, i + 1, show(koi8, -1),
		         show(round_lines[i], -1));

		text_fprintf(out, "%s\n", koi8);
	}

	check_at(line, fgetc(in) == EOF, "%s: more lines", what);

	fclose(in);
	check_at(line, fclose(out) == 0, "%s: fclose() failed", what);
}

static void test_round_trip(void)
{
	static unsigned long rng_state = 2463534242UL;
	FILE *fp;
	long len;
	int i;

	/* Line 0: every printable byte; the others random ones */
	for (i = 0; i < ROUND_LINES; i++)
	{
		int n = 0, c;

		if (!i)
		{
			for (c = 0x20; c < 0x100; c++)
			{
				if (koi8_isprint(c)) round_lines[i][n++] = (char)c;
			}
		}
		else
		{
			int max;

			/* xorshift */
			rng_state ^= (rng_state << 13) & 0xFFFFFFFFUL;
			rng_state ^= rng_state >> 17;
			rng_state ^= (rng_state << 5) & 0xFFFFFFFFUL;

			/* Some lines of the longest, 1022 characters */
			max = (i % 10) ? (int)(rng_state % 120) : FGETS_SIZE - 2;

			while (n < max)
			{
				rng_state ^= (rng_state << 13) & 0xFFFFFFFFUL;
				rng_state ^= rng_state >> 17;
				rng_state ^= (rng_state << 5) & 0xFFFFFFFFUL;

				c = 0x20 + (int)(rng_state % 0xE0);
				if (koi8_isprint(c)) round_lines[i][n++] = (char)c;
			}
		}

		round_lines[i][n] = '\0';
	}

	/* Write them as the knowledge menu and remove_old_dump() do */
	fp = open_out(OUT_FILE);
	for (i = 0; i < ROUND_LINES; i++)
	{
		CHECK(text_fprintf(fp, "%s\n", round_lines[i]) > 0,
		      "line %d: error", i + 1);
	}
	CHECK(fclose(fp) == 0, "fclose() failed");

	/* Read them back, and write them again into REF_FILE */
	read_back_at(__LINE__, "once");

	/* REF_FILE holds the same bytes, and they come back once more */
	len = read_file(OUT_FILE, want, FILE_MAX);
	CHECK((read_file(REF_FILE, got, FILE_MAX) == len) &&
	      !memcmp(got, want, (size_t)len), "the copy differs");
	CHECK(rename(REF_FILE, OUT_FILE) == 0, "cannot rename %s", REF_FILE);
	read_back_at(__LINE__, "twice");
}


/*
 * Errors are reported as by fprintf(), fputs() and fputc(): writing to a
 * stream that is open for reading only fails, and so do the functions;
 * a conversion that fails writes nothing
 */
static void test_errors(void)
{
	static const wchar_t wide[] = { 0x430, 0 };
	char buf[16];
	FILE *fp;
	long len;
	int n;

	/* The file, with one line */
	fp = open_out(OUT_FILE);
	fputs("old\n", fp);
	fclose(fp);

	/* fputc() fails on the stream, so this test makes sense */
	fp = fopen(OUT_FILE, "r");
	if (!fp)
	{
		CHECK(FALSE, "cannot open %s", OUT_FILE);
		return;
	}
	CHECK(fputc('a', fp) == EOF, "fputc() on a stream open for reading did "
	      "not fail; the test is wrong");
	clearerr(fp);

	CHECK(text_fputc('a', fp) == EOF, "text_fputc() of ASCII did not fail");
	clearerr(fp);
	CHECK(text_fputc(0xC1, fp) == EOF, "text_fputc() of 0xC1 did not fail");
	clearerr(fp);
	CHECK(text_fputc(0, fp) == EOF, "text_fputc() of 0 did not fail");
	clearerr(fp);
	CHECK(text_fputs("abc", fp) == EOF, "text_fputs() did not fail");
	clearerr(fp);
	CHECK(text_fputs("\xC1\xC2", fp) == EOF, "text_fputs() did not fail");
	clearerr(fp);
	n = text_fprintf(fp, "%s %d", "\xC1", 1);
	CHECK(n < 0, "text_fprintf() did not fail: %d", n);
	clearerr(fp);
	n = text_fprintf(fp, "%c", 0);
	CHECK(n < 0, "text_fprintf() of '\\0' did not fail: %d", n);
	clearerr(fp);
	n = text_fprintf(fp, "%s", all_bytes(text, 5000));
	CHECK(n < 0, "text_fprintf() of 5000 bytes did not fail: %d", n);
	fclose(fp);

	/* The file is as it was */
	len = read_file(OUT_FILE, got, FILE_MAX);
	CHECK((len == 4) && !memcmp(got, "old\n", 4), "the file changed: %s",
	      show(got, (len < 0) ? 0 : len));

	/*
	 * A conversion that fails: "%ls" of the small letter a (U+0430), which
	 * the C locale does not have.  If the C library formats it anyway,
	 * there is nothing to test.
	 */
	n = snprintf(buf, sizeof(buf), "%ls", wide);
	if (n >= 0)
	{
		printf("    (snprintf() of %%ls of U+0430 in the C locale gives %d, "
		       "not an error: that case is not tested)\n", n);
	}
	else
	{
		fp = open_out(OUT_FILE);
		n = text_fprintf(fp, "abc%ls", wide);
		CHECK(n < 0, "text_fprintf() of %%ls did not fail: %d", n);
		CLOSE_EXPECT(fp, "", 0, "after the failed %ls");

		/* Long, so that the second try fails too */
		fp = open_out(OUT_FILE);
		n = text_fprintf(fp, "%s%ls", all_bytes(text, 5000), wide);
		CHECK(n < 0, "text_fprintf() of 5000 bytes and %%ls did not fail: %d",
		      n);
		CLOSE_EXPECT(fp, "", 0, "after the failed long %ls");
	}
}


/**** Main ****/

static const struct
{
	void (*func)(void);
	const char *name;
} tests[] =
{
	{ test_fputc, "text_fputc(): every byte, its character in UTF-8" },
	{ test_fputs, "text_fputs(): Russian, io, box drawing, ASCII as it is" },
	{ test_fprintf, "text_fprintf(): the conversions; ASCII as fprintf()" },
	{ test_columns, "widths and precisions count characters, not bytes" },
	{ test_long, "long results are written whole" },
	{ test_vfprintf, "text_vfprintf() with a va_list" },
	{ test_round_trip, "the lines come back through koi8_line_from_utf8()" },
	{ test_errors, "write errors and failed conversions are reported" }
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
			printf("test_text: FAILED %2d. %s (%ld of %ld checks failed)\n",
			       i + 1, tests[i].name, test_failures, checks - before);
		}
		else
		{
			printf("test_text: ok     %2d. %s (%ld checks)\n", i + 1,
			       tests[i].name, checks - before);
		}
	}

	remove(OUT_FILE);
	remove(REF_FILE);

	if (failed)
	{
		printf("test_text: FAIL: %d of %d tests failed (%ld of %ld checks)\n",
		       failed, n, failures, checks);
		return (1);
	}

	printf("test_text: OK: %d tests passed (%ld checks)\n", n, checks);
	return (0);
}
