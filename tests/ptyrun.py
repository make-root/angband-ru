#!/usr/bin/env python3
"""Run the game in a pseudo-terminal, send keys and look for expected text.

The game always runs on a temporary copy of lib/, so neither the working
tree nor the real ~/.angband/Angband is written to.  Only the standard
library is used (pty and friends), so the script works on macOS and Linux.

See tests/README.md for the full description.  Example:

    tests/ptyrun.py --timeout 10 --expect 'Провалы Ангбэнда' -- -mgcu

The game runs in the locale ru_RU.UTF-8 by default (--locale), and its
output is decoded as UTF-8 (--encoding).

Exit status: 0 if every expected text was found, 1 if some was not,
2 on a usage error or if the run itself failed.
"""

import argparse
import codecs
import collections
import errno
import fcntl
import os
import pty
import select
import shutil
import signal
import string
import struct
import sys
import tempfile
import termios
import time

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEFAULT_GAME = os.path.join(REPO, 'src', 'angband')
DEFAULT_LIB = os.path.join(REPO, 'lib')

TERM = 'xterm-256color'
# The locale of the game's terminal: UTF-8, as --encoding.
DEFAULT_LOCALE = 'ru_RU.UTF-8'
COLS, ROWS = 80, 24

# How long to keep reading after the game has exited (or was killed),
# in case the pseudo-terminal does not report end of file.
DRAIN_SECONDS = 2.0


class UsageError(Exception):
    """A bad option value; reported with exit status 2."""


# ---------------------------------------------------------------------------
# Keys
# ---------------------------------------------------------------------------

# The escapes of the game's own macro syntax (text_to_ascii() in
# src/util.c), plus \p for pauses.
SIMPLE_ESCAPES = {
    'e': b'\x1b', 's': b' ', 'b': b'\b', 'n': b'\n', 'r': b'\r',
    't': b'\t', 'a': b'\a', '\\': b'\\', '^': b'^',
}


def parse_keys(spec, encoding, delay):
    """Turn a key spec into a list of ('send', bytes) and ('pause', seconds).

    Plain characters are encoded with `encoding`.  Escapes:
    \\e \\s \\b \\n \\r \\t \\a \\\\ \\^ \\xNN, ^X for Ctrl-X,
    \\p for a pause of `delay` seconds and \\p{SECONDS} for a given pause.
    """
    actions = []
    buf = bytearray()

    def flush():
        if buf:
            actions.append(('send', bytes(buf)))
            buf.clear()

    i, n = 0, len(spec)
    while i < n:
        c = spec[i]
        if c == '\\':
            if i + 1 >= n:
                raise UsageError('backslash at the end of keys %r' % spec)
            e = spec[i + 1]
            i += 2
            if e in SIMPLE_ESCAPES:
                buf += SIMPLE_ESCAPES[e]
            elif e == 'x':
                digits = spec[i:i + 2]
                if len(digits) != 2 or any(d not in string.hexdigits
                                           for d in digits):
                    raise UsageError('\\x needs two hex digits in keys %r'
                                     % spec)
                buf.append(int(digits, 16))
                i += 2
            elif e == 'p':
                seconds = delay
                if spec.startswith('{', i):
                    j = spec.find('}', i)
                    if j < 0:
                        raise UsageError('\\p{ without } in keys %r' % spec)
                    try:
                        seconds = float(spec[i + 1:j])
                    except ValueError:
                        seconds = -1.0
                    if not seconds >= 0:
                        raise UsageError('bad pause %r in keys %r'
                                         % (spec[i + 1:j], spec))
                    i = j + 1
                flush()
                actions.append(('pause', seconds))
            else:
                raise UsageError('unknown escape \\%s in keys %r' % (e, spec))
        elif c == '^':
            if i + 1 >= n or ord(spec[i + 1]) > 0x7f:
                raise UsageError('^ must be followed by an ASCII character '
                                 '(use \\^ for a caret) in keys %r' % spec)
            buf.append(ord(spec[i + 1]) & 0x1f)
            i += 2
        else:
            try:
                buf += c.encode(encoding)
            except UnicodeEncodeError:
                raise UsageError('%r cannot be encoded in %s (keys %r)'
                                 % (c, encoding, spec))
            i += 1
    flush()
    return actions


def read_key_steps(sources):
    """Collect key steps from --keys and --keys-file, in command line order.

    Returns a list of (label, spec).  In a keys file every line is a step;
    blank lines and lines starting with '#' are skipped, and whitespace at
    both ends of a line is ignored (write \\s for a space there).
    """
    steps = []
    for kind, value in sources:
        if kind == 'keys':
            steps.append(('--keys %s' % value, value))
            continue
        try:
            with open(value, encoding='utf-8') as f:
                lines = f.read().splitlines()
        except (OSError, UnicodeDecodeError) as e:
            raise UsageError('cannot read keys file %s: %s' % (value, e))
        for number, line in enumerate(lines, 1):
            line = line.strip()
            if line and not line.startswith('#'):
                steps.append(('%s:%d: %s' % (value, number, line), line))
    return steps


def build_actions(steps, encoding, delay):
    """Every step is a pause of `delay` seconds followed by its keys.

    Returns a deque of (kind, value, step index, step label).
    """
    actions = collections.deque()
    for index, (label, spec) in enumerate(steps):
        actions.append(('pause', delay, index, label))
        for kind, value in parse_keys(spec, encoding, delay):
            actions.append((kind, value, index, label))
    return actions


# ---------------------------------------------------------------------------
# Terminal emulation
# ---------------------------------------------------------------------------

# DEC special graphics (ESC ( 0), used by curses for line drawing.
DEC_GRAPHICS = {
    '`': '◆', 'a': '▒', 'b': '␉', 'c': '␌',
    'd': '␍', 'e': '␊', 'f': '°', 'g': '±',
    'h': '␤', 'i': '␋', 'j': '┘', 'k': '┐',
    'l': '┌', 'm': '└', 'n': '┼', 'o': '⎺',
    'p': '⎻', 'q': '─', 'r': '⎼', 's': '⎽',
    't': '├', 'u': '┤', 'v': '┴', 'w': '┬',
    'x': '│', 'y': '≤', 'z': '≥', '{': 'π',
    '|': '≠', '}': '£', '~': '·',
}


class Terminal:
    """A small xterm emulator, enough to rebuild the screen from curses.

    It keeps two things:
    - the screen: ROWS lines of COLS characters;
    - the text: everything printed, without control sequences.  Wherever
      the cursor jumps, the text gets a line break, so pieces from
      different places of the screen are not glued together.

    Colours and other attributes are ignored.  Switching to the alternate
    screen is ignored too, so when the game leaves curses its last screen
    stays, and what it prints on exit appears below it.
    """

    def __init__(self, cols=COLS, rows=ROWS):
        self.cols = cols
        self.rows = rows
        self.text = []
        self.at_break = True
        self.state = self._ground
        self.seq = ''
        self.reset()

    def reset(self):
        self.grid = [[' '] * self.cols for _ in range(self.rows)]
        self.x = self.y = 0
        self.top, self.bottom = 0, self.rows - 1
        self.wrap_pending = False
        self.autowrap = True
        self.insert_mode = False
        self.charsets = ['B', 'B']
        self.shift = 0
        self.saved = (0, 0, ['B', 'B'], 0)
        self.last_char = None

    # -- public interface --------------------------------------------------

    def feed(self, data):
        for ch in data:
            self.state(ch)

    def lines(self):
        return [''.join(row) for row in self.grid]

    def get_text(self):
        return ''.join(self.text)

    # -- text and cursor helpers -------------------------------------------

    def _break(self):
        if not self.at_break:
            self.text.append('\n')
            self.at_break = True

    def _move(self, y, x):
        self.y = min(max(y, 0), self.rows - 1)
        self.x = min(max(x, 0), self.cols - 1)
        self.wrap_pending = False
        self._break()

    def _put(self, ch):
        if self.charsets[self.shift] == '0':
            ch = DEC_GRAPHICS.get(ch, ch)
        if self.wrap_pending:
            self.x = 0
            self._linefeed()
        self.wrap_pending = False
        row = self.grid[self.y]
        if self.insert_mode:
            row.insert(self.x, ch)
            row.pop()
        else:
            row[self.x] = ch
        self.last_char = ch
        self.text.append(ch)
        self.at_break = False
        if self.x < self.cols - 1:
            self.x += 1
        elif self.autowrap:
            self.wrap_pending = True

    def _blank_lines(self, count):
        return [[' '] * self.cols for _ in range(count)]

    def _scroll_up(self, count, top=None):
        """Scroll lines top..bottom up; blank lines come in at the bottom."""
        top = self.top if top is None else top
        count = min(count, self.bottom - top + 1)
        if count > 0:
            del self.grid[top:top + count]
            at = self.bottom - count + 1
            self.grid[at:at] = self._blank_lines(count)

    def _scroll_down(self, count, top=None):
        """Scroll lines top..bottom down; blank lines come in at the top."""
        top = self.top if top is None else top
        count = min(count, self.bottom - top + 1)
        if count > 0:
            del self.grid[self.bottom - count + 1:self.bottom + 1]
            self.grid[top:top] = self._blank_lines(count)

    def _linefeed(self):
        if self.y == self.bottom:
            self._scroll_up(1)
        elif self.y < self.rows - 1:
            self.y += 1

    def _reverse_index(self):
        if self.y == self.top:
            self._scroll_down(1)
        elif self.y > 0:
            self.y -= 1

    def _tab(self, count):
        x = self.x
        for _ in range(count):
            x = (x // 8 + 1) * 8
        self._move(self.y, x)

    def _back_tab(self, count):
        x = self.x
        for _ in range(count):
            x = (x - 1) // 8 * 8 if x > 0 else 0
        self._move(self.y, x)

    def _save_cursor(self):
        self.saved = (self.y, self.x, list(self.charsets), self.shift)

    def _restore_cursor(self):
        y, x, charsets, shift = self.saved
        self.charsets = list(charsets)
        self.shift = shift
        self._move(y, x)

    def _erase(self, y, x0, x1):
        row = self.grid[y]
        for x in range(max(x0, 0), min(x1, self.cols)):
            row[x] = ' '

    # -- parser states -----------------------------------------------------

    def _ground(self, ch):
        if ch == '\x1b':
            self.state = self._escape
        elif ch < ' ' or ch == '\x7f':
            self._control(ch)
        elif '\x80' <= ch <= '\x9f':
            pass                        # C1 controls: ignored
        else:
            self._put(ch)

    def _control(self, ch):
        if ch == '\r':
            self._move(self.y, 0)
        elif ch in '\n\x0b\x0c':
            self.wrap_pending = False
            self._linefeed()
            self._break()
        elif ch == '\b':
            self._move(self.y, self.x - 1)
        elif ch == '\t':
            self._tab(1)
        elif ch == '\x0e':
            self.shift = 1
        elif ch == '\x0f':
            self.shift = 0
        # BEL, NUL and the rest: ignored

    def _escape(self, ch):
        self.state = self._ground
        if ch == '[':
            self.seq = ''
            self.state = self._csi
        elif ch in ']PX^_':
            self.state = self._string
        elif ch in '()*+-./':
            self.seq = ch
            self.state = self._charset
        elif ch in '#% ':
            self.state = self._skip_one
        elif ch == '7':
            self._save_cursor()
        elif ch == '8':
            self._restore_cursor()
        elif ch == 'D':
            self._linefeed()
            self._break()
        elif ch == 'E':
            self._move(self.y, 0)
            self._linefeed()
        elif ch == 'M':
            self._reverse_index()
            self._break()
        elif ch == 'c':
            self.reset()
            self._break()
        elif ch == '\x1b':
            self.state = self._escape
        # ESC = and ESC > (keypad modes) and the rest: ignored

    def _charset(self, ch):
        self.state = self._ground
        if self.seq == '(':
            self.charsets[0] = ch
        elif self.seq == ')':
            self.charsets[1] = ch

    def _skip_one(self, ch):
        self.state = self._ground

    def _string(self, ch):
        # OSC, DCS and the like: skipped up to BEL or ESC \.
        if ch == '\x07':
            self.state = self._ground
        elif ch == '\x1b':
            self.state = self._string_escape

    def _string_escape(self, ch):
        self.state = self._ground
        if ch != '\\':
            self._escape(ch)

    def _csi(self, ch):
        if ch == '\x1b':
            self.state = self._escape
        elif ch < ' ':
            self._control(ch)
        elif ch <= '?':
            self.seq += ch              # parameters and intermediates
        elif ch <= '~':
            self.state = self._ground
            self._csi_dispatch(self.seq, ch)
        else:
            self.state = self._ground

    def _csi_dispatch(self, seq, final):
        private = ''
        if seq[:1] in ('<', '=', '>', '?'):
            private, seq = seq[0], seq[1:]
        if any(c not in '0123456789;:' for c in seq):
            return                      # intermediate bytes: not handled
        args = [int(p) if p else 0
                for p in seq.replace(':', ';').split(';')] if seq else []

        def arg(i, default=1):
            value = args[i] if i < len(args) else 0
            return value if value else default

        if private == '?':
            if final in 'hl' and 7 in args:
                self.autowrap = final == 'h'
            return
        if private:
            return

        y, x = self.y, self.x
        if final == 'A':
            self._move(y - arg(0), x)
        elif final in 'Be':
            self._move(y + arg(0), x)
        elif final in 'Ca':
            self._move(y, x + arg(0))
        elif final == 'D':
            self._move(y, x - arg(0))
        elif final == 'E':
            self._move(y + arg(0), 0)
        elif final == 'F':
            self._move(y - arg(0), 0)
        elif final in 'G`':
            self._move(y, arg(0) - 1)
        elif final in 'Hf':
            self._move(arg(0) - 1, arg(1) - 1)
        elif final == 'd':
            self._move(arg(0) - 1, x)
        elif final == 'I':
            self._tab(arg(0))
        elif final == 'Z':
            self._back_tab(arg(0))
        elif final == 'J':
            mode = arg(0, 0)
            if mode == 0:
                self._erase(y, x, self.cols)
                for row in range(y + 1, self.rows):
                    self._erase(row, 0, self.cols)
            elif mode == 1:
                for row in range(0, y):
                    self._erase(row, 0, self.cols)
                self._erase(y, 0, x + 1)
            else:
                for row in range(self.rows):
                    self._erase(row, 0, self.cols)
        elif final == 'K':
            mode = arg(0, 0)
            if mode == 0:
                self._erase(y, x, self.cols)
            elif mode == 1:
                self._erase(y, 0, x + 1)
            else:
                self._erase(y, 0, self.cols)
        elif final == 'X':
            self._erase(y, x, x + arg(0))
        elif final == '@':
            row = self.grid[y]
            row[x:x] = [' '] * min(arg(0), self.cols - x)
            del row[self.cols:]
        elif final == 'P':
            row = self.grid[y]
            count = min(arg(0), self.cols - x)
            del row[x:x + count]
            row.extend([' '] * count)
        elif final == 'L':
            if self.top <= y <= self.bottom:
                self._scroll_down(arg(0), top=y)
                self._move(y, 0)
        elif final == 'M':
            if self.top <= y <= self.bottom:
                self._scroll_up(arg(0), top=y)
                self._move(y, 0)
        elif final == 'S':
            self._scroll_up(arg(0))
        elif final == 'T':
            if len(args) <= 1:
                self._scroll_down(arg(0))
        elif final == 'b':
            if self.last_char is not None:
                for _ in range(min(arg(0), self.cols * self.rows)):
                    self._put(self.last_char)
        elif final == 'r':
            top, bottom = arg(0) - 1, arg(1, self.rows) - 1
            if 0 <= top < bottom < self.rows:
                self.top, self.bottom = top, bottom
                self._move(0, 0)
        elif final == 's' and not args:
            self._save_cursor()
        elif final == 'u' and not args:
            self._restore_cursor()
        elif final in 'hl':
            if 4 in args:
                self.insert_mode = final == 'h'
        # SGR (m), device queries and the rest: ignored


# ---------------------------------------------------------------------------
# Running the game
# ---------------------------------------------------------------------------

def check_env_items(items):
    for item in items:
        if not item.partition('=')[0]:
            raise UsageError('bad --env %r' % item)


def make_env(locale, lib_dir, extra):
    env = {k: v for k, v in os.environ.items()
           if not k.startswith('LC_')
           and k not in ('LANG', 'LINES', 'COLUMNS')}
    env['TERM'] = TERM
    env['LANG'] = locale
    env['LC_ALL'] = locale
    env['ANGBAND_PATH'] = lib_dir
    for item in extra:
        name, sep, value = item.partition('=')
        if sep:
            env[name] = value
        else:
            env.pop(name, None)
    return env


def describe_status(status):
    code = os.waitstatus_to_exitcode(status)
    if code < 0:
        try:
            name = signal.Signals(-code).name
        except ValueError:
            name = str(-code)
        return 'was killed by signal %s' % name
    return 'exited with status %d' % code


def decode_error(raw, encoding):
    """Why the bytes raw are not valid in encoding, or None if they are."""
    try:
        bytes(raw).decode(encoding)
    except UnicodeDecodeError as e:
        return '%s at byte %d of %d' % (e.reason, e.start, len(raw))
    return None


def screen_text(lines):
    return '\n'.join(line.rstrip() for line in lines) + '\n'


class Run:
    """One run of the game: what was read, what was found, how it ended."""

    def __init__(self, encoding, expectations):
        self.decoder = codecs.getincrementaldecoder(encoding)(errors='replace')
        self.term = Terminal()
        self.raw = bytearray()
        self.expectations = expectations
        self.found = set()
        self.snapshots = []             # (title, lines or None if unchanged)
        self.last_lines = None
        self.status = None
        self.timed_out = False
        self.elapsed = 0.0
        self.steps_left = 0

    def take_output(self, data, final=False):
        self.raw += data
        self.term.feed(self.decoder.decode(data, final))
        lines = self.term.lines()
        for text in self.expectations:
            if text not in self.found and any(text in l for l in lines):
                self.found.add(text)

    def finish(self):
        self.take_output(b'', final=True)
        text = self.term.get_text()
        for expected in self.expectations:
            if expected in text:
                self.found.add(expected)

    def snapshot(self, title, force=False):
        lines = self.term.lines()
        same = lines == self.last_lines and not force
        self.snapshots.append((title, None if same else lines))
        self.last_lines = lines


def read_some(fd, run, timeout):
    """Wait up to `timeout` seconds for output and take what is there.

    Returns False at end of file: the game has closed the terminal.
    """
    ready, _, _ = select.select([fd], [], [], max(timeout, 0))
    if not ready:
        return True
    try:
        data = os.read(fd, 65536)
    except OSError as e:
        if e.errno != errno.EIO:        # Linux reports EOF on a pty as EIO
            raise
        data = b''
    if not data:
        return False
    run.take_output(data)
    return True


def drain(fd, run):
    """Take all output that is ready now.  Returns False at end of file."""
    while True:
        size = len(run.raw)
        if not read_some(fd, run, 0):
            return False
        if len(run.raw) == size:
            return True


def write_all(fd, data):
    while data:
        data = data[os.write(fd, data):]


def child(argv, env, cwd):
    """In the forked child: set the window size and start the game."""
    try:
        fcntl.ioctl(0, termios.TIOCSWINSZ,
                    struct.pack('HHHH', ROWS, COLS, 0, 0))
        os.chdir(cwd)
        os.execve(argv[0], argv, env)
    except BaseException as e:          # never return into the parent's code
        try:
            os.write(2, ('ptyrun: cannot run %s: %s\r\n'
                         % (argv[0], e)).encode('utf-8', 'replace'))
        finally:
            os._exit(127)


def drive(argv, env, cwd, actions, timeout, run):
    """Run the game, send the keys and record everything in `run`."""
    start = time.monotonic()
    deadline = start + timeout
    pid, fd = pty.fork()
    if pid == 0:
        child(argv, env, cwd)
    is_open = True                      # no end of file yet
    got_output = False
    pause_end = None
    drain_until = None
    try:
        while True:
            now = time.monotonic()
            if run.status is None and now >= deadline:
                run.timed_out = True
                os.kill(pid, signal.SIGKILL)
                run.status = os.waitpid(pid, 0)[1]
                run.elapsed = time.monotonic() - start
                drain_until = time.monotonic() + DRAIN_SECONDS
            if run.status is not None and (not is_open or now >= drain_until):
                break

            # Keys go only after the first output: the game drops input
            # that arrives before it has set up the terminal.
            wait = 0.05
            while got_output and is_open and run.status is None and actions:
                kind, value, index, label = actions[0]
                if kind == 'pause':
                    if pause_end is None:
                        pause_end = now + value
                    if now < pause_end:
                        wait = min(wait, pause_end - now)
                        break
                    pause_end = None
                    actions.popleft()
                    continue
                if not drain(fd, run):
                    is_open = False
                    break
                run.snapshot('before step %d, %s (%.2f s)'
                             % (index + 1, label, time.monotonic() - start))
                try:
                    write_all(fd, value)
                except OSError:
                    break               # the game is gone
                actions.popleft()

            if is_open:
                size = len(run.raw)
                limit = deadline if run.status is None else drain_until
                is_open = read_some(fd, run, min(wait, limit - now))
                got_output = got_output or len(run.raw) > size
            else:
                time.sleep(0.05)

            if run.status is None:
                done, status = os.waitpid(pid, os.WNOHANG)
                if done:
                    run.status = status
                    run.elapsed = time.monotonic() - start
                    drain_until = time.monotonic() + DRAIN_SECONDS
    finally:
        if run.status is None:          # interrupted: do not leave it behind
            try:
                os.kill(pid, signal.SIGKILL)
                run.status = os.waitpid(pid, 0)[1]
            except OSError:
                pass
        os.close(fd)
    run.steps_left = len({a[2] for a in actions if a[0] == 'send'})
    run.finish()
    run.snapshot('final screen (%.2f s, game %s%s)'
                 % (run.elapsed, describe_status(run.status),
                    ', timeout' if run.timed_out else ''), force=True)


# ---------------------------------------------------------------------------
# Command line
# ---------------------------------------------------------------------------

def parse_args(argv):
    if '--' in argv:
        cut = argv.index('--')
        argv, game_args = argv[:cut], argv[cut + 1:]
    else:
        game_args = []

    p = argparse.ArgumentParser(
        prog='ptyrun.py',
        usage='%(prog)s [options] [-- game arguments]',
        description='Run the game in a pseudo-terminal (%s, %dx%d) on a '
                    'temporary copy of lib/, send keys and look for expected '
                    'text in the output.  See tests/README.md.'
                    % (TERM, COLS, ROWS))
    p.add_argument('--game', default=DEFAULT_GAME,
                   help='game binary (default: src/angband of this tree)')
    p.add_argument('--lib', default=DEFAULT_LIB,
                   help='lib directory to copy (default: lib of this tree)')
    p.add_argument('--locale', default=DEFAULT_LOCALE,
                   help='value for LANG and LC_ALL; other LC_* are removed '
                        '(default: %s)' % DEFAULT_LOCALE)
    p.add_argument('--env', action='append', default=[],
                   metavar='NAME=VALUE',
                   help='set a variable for the game; NAME alone unsets it '
                        '(repeatable)')
    p.add_argument('--encoding', default='utf-8',
                   help='decode the output with this encoding, e.g. koi8-r '
                        '(default: utf-8)')
    p.add_argument('--strict', action='store_true',
                   help='fail (exit status 1) if the output is not valid in '
                        'the --encoding (it is always reported)')
    p.add_argument('--keys', dest='steps', action='append',
                   type=lambda s: ('keys', s), metavar='KEYS',
                   help='one step of keys (repeatable)')
    p.add_argument('--keys-file', dest='steps', action='append',
                   type=lambda s: ('file', s), metavar='FILE',
                   help='steps of keys from a file, one step per line '
                        '(repeatable)')
    p.add_argument('--key-encoding', metavar='ENCODING',
                   help='encoding for non-ASCII characters in keys '
                        '(default: the --encoding value)')
    p.add_argument('--delay', type=float, default=0.6, metavar='SECONDS',
                   help='pause before every step, and for \\p (default: 0.6)')
    p.add_argument('--expect', action='append', default=[], metavar='TEXT',
                   help='text that must appear in the output (repeatable)')
    p.add_argument('--timeout', type=float, default=30.0, metavar='SECONDS',
                   help='kill the game after this time (default: 30)')
    p.add_argument('--raw-out', metavar='FILE',
                   help='save the raw output bytes')
    p.add_argument('--text-out', metavar='FILE',
                   help='save the output without control sequences (UTF-8)')
    p.add_argument('--screen-out', metavar='FILE',
                   help='save the screen before every step and at the end '
                        '(UTF-8)')
    p.add_argument('--keep-lib', metavar='DIR',
                   help='copy the temporary lib/ to DIR after the run '
                        '(DIR must not exist)')
    p.add_argument('--no-user-dir', action='store_true',
                   help='do not pass -du=<temporary lib>/user to the game')
    p.add_argument('--show-screen', action='store_true',
                   help='print the final screen (it is printed anyway when '
                        'some expected text is missing)')
    args = p.parse_args(argv)
    args.game_args = game_args
    args.steps = args.steps or []
    if args.key_encoding is None:
        args.key_encoding = args.encoding
    return args


def check_args(args):
    for name in (args.encoding, args.key_encoding):
        try:
            codecs.lookup(name)
        except LookupError:
            raise UsageError('unknown encoding %r' % name)
    if not (args.delay >= 0 and args.timeout > 0):
        raise UsageError('--delay must be >= 0 and --timeout > 0')
    check_env_items(args.env)
    args.game = os.path.abspath(args.game)
    args.lib = os.path.abspath(args.lib)
    if not (os.path.isfile(args.game) and os.access(args.game, os.X_OK)):
        raise UsageError('no game binary %s (build it: ./configure && make)'
                         % args.game)
    if not os.path.isdir(args.lib):
        raise UsageError('no lib directory %s' % args.lib)
    if args.keep_lib:
        args.keep_lib = os.path.abspath(args.keep_lib)
        if os.path.lexists(args.keep_lib):
            raise UsageError('--keep-lib %s already exists' % args.keep_lib)


def save_outputs(args, run):
    if args.raw_out:
        with open(args.raw_out, 'wb') as f:
            f.write(run.raw)
    if args.text_out:
        with open(args.text_out, 'w', encoding='utf-8') as f:
            f.write(run.term.get_text())
    if args.screen_out:
        with open(args.screen_out, 'w', encoding='utf-8') as f:
            for title, lines in run.snapshots:
                f.write('=== %s ===\n' % title)
                f.write('(screen unchanged)\n' if lines is None
                        else screen_text(lines))


def report(args, argv, run):
    print('ptyrun: command: %s' % ' '.join(argv))
    if run.timed_out:
        print('ptyrun: timeout: the game was killed after %.1f s'
              % run.elapsed)
    else:
        print('ptyrun: game %s after %.2f s'
              % (describe_status(run.status), run.elapsed))
    if run.steps_left:
        print('ptyrun: %d key step(s) were not sent' % run.steps_left)
    missing = [t for t in args.expect if t not in run.found]
    for text in args.expect:
        print('ptyrun: %s %r' % ('MISSING' if text in missing else 'found  ',
                                 text))
    bad = decode_error(run.raw, args.encoding)
    if bad:
        print('ptyrun: %s: the output is not valid %s: %s'
              % ('FAIL' if args.strict else 'note', args.encoding, bad))
    failed = missing or (bad and args.strict)
    if failed or args.show_screen:
        title, lines = run.snapshots[-1]
        print('ptyrun: %s:' % title)
        print('-' * COLS)
        sys.stdout.write(screen_text(lines))
        print('-' * COLS)
    if args.keep_lib:
        print('ptyrun: lib copy kept in %s' % args.keep_lib)
    print('ptyrun: %s: %d of %d expected text(s) found'
          % ('FAIL' if failed else 'OK', len(args.expect) - len(missing),
             len(args.expect)))
    return 1 if failed else 0


def main(argv):
    for stream in (sys.stdout, sys.stderr):
        stream.reconfigure(errors='backslashreplace')
    # Let a plain kill run the clean-up below.
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(2))
    try:
        args = parse_args(argv)
        check_args(args)
        actions = build_actions(read_key_steps(args.steps),
                                args.key_encoding, args.delay)
    except UsageError as e:
        print('ptyrun: %s' % e, file=sys.stderr)
        return 2

    tmp = tempfile.mkdtemp(prefix='ptyrun-')
    try:
        lib = os.path.join(tmp, 'lib')
        shutil.copytree(args.lib, lib, symlinks=True)
        os.makedirs(os.path.join(lib, 'user'), exist_ok=True)
        game_argv = [args.game]
        if not args.no_user_dir:
            game_argv.append('-du=' + os.path.join(lib, 'user'))
        game_argv += args.game_args
        env = make_env(args.locale, lib, args.env)

        # A Unix build of the game has FIXED_PATHS: it ignores ANGBAND_PATH
        # and takes ./lib/.  So the game runs in `tmp`, next to the copy,
        # and ANGBAND_PATH points to the copy for builds without it.
        run = Run(args.encoding, args.expect)
        drive(game_argv, env, tmp, actions, args.timeout, run)

        save_outputs(args, run)
        if args.keep_lib:
            shutil.copytree(lib, args.keep_lib, symlinks=True)
        return report(args, game_argv, run)
    except OSError as e:
        print('ptyrun: %s' % e, file=sys.stderr)
        return 2
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
