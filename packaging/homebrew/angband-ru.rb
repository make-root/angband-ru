# The Homebrew formula of angband-ru, for a tap of its own (task T9.3).
# It builds the game from the release tarball of
# packaging/release/make-tarball.sh.  This file is a template: homepage
# and the address in url are placeholders (example.invalid), and sha256
# is a placeholder too.  packaging/release/render.sh writes the formula
# to publish, with the address of the release, the SHA-256 of the
# tarball and the home page, into
# dist/release/homebrew-tap/Formula/angband-ru.rb.  See "The Homebrew
# formula" in BUILDING.md.
class AngbandRu < Formula
  desc "Russian translation of the dungeon exploration game Angband 3.0.5"
  homepage "https://example.invalid/angband-ru"
  url "https://example.invalid/angband-ru/releases/3.0.5r-utf8/angband-ru-3.0.5r-utf8.tar.gz"
  # Homebrew takes "8" for the version from the name of the tarball.
  version "3.0.5r-utf8"
  sha256 "SHA-256-OF-THE-RELEASE-TARBALL"
  # The game: the Moria/Angband license of COPYING.eng, which allows
  # copying and distribution only for educational, research and not for
  # profit purposes; SPDX has no identifier for it.  Built into the
  # program: Lua 5.0.1 (MIT) and tolua, in src/lua.
  license :cannot_represent

  # The C sources are UTF-8 and the game keeps its text in KOI8-R: they
  # are compiled with -fexec-charset=KOI8-R, which clang does not accept,
  # and configure stops with clang.  With fails_with :clang Homebrew
  # builds with the GCC of the formula gcc (gcc-<major version>).  The
  # program uses only libraries of the system, so GCC is needed only to
  # build it.
  depends_on "gcc" => :build
  uses_from_macos "ncurses"

  fails_with :clang do
    cause "the game needs -fexec-charset=KOI8-R, which clang does not accept"
  end

  def install
    # --enable-user-dirs: the game only reads its lib folder, which is
    # built into the program, and writes into the user directory of each
    # user, ~/.angband/Angband-ru; no setgid.  The program is installed
    # as angband-ru.  Homebrew copies readme.txt, history.txt and
    # COPYING.eng into the prefix by itself.
    system "./configure", *std_configure_args,
                          "--enable-user-dirs",
                          "--with-libpath=#{pkgshare}/lib"
    system "make"
    system "make", "install"
  end

  def caveats
    <<~EOS
      The game is in Russian.  Start it with:
        angband-ru
      The installed files are only read.  The game keeps the savefiles,
      high scores, data caches, pref files and character dumps of each
      user in ~/.angband/Angband-ru, which it creates; uninstalling the
      formula leaves that directory.
      The terminal must use UTF-8 (the default of Terminal and iTerm2) or
      KOI8-R; for a KOI8-R terminal start the game with:
        LC_ALL=ru_RU.KOI8-R angband-ru
    EOS
  end

  test do
    require "pty"
    require "timeout"

    # The game is a full-screen curses program.  Run it in a
    # pseudo-terminal of 80x24 in a UTF-8 locale, with its user directory
    # in testpath (-du=), as a new character (-n): it builds its data
    # caches from lib/edit, shows the title screen and then the first menu
    # of the character creation, where Ctrl-X quits.  Escape goes past the
    # title screen and the message that there is no savefile; the game
    # throws away keys typed ahead, so it is sent until the menu is there.
    env = {
      "TERM"    => "xterm",
      "LINES"   => "24",
      "COLUMNS" => "80",
      "LC_ALL"  => OS.mac? ? "ru_RU.UTF-8" : "C.UTF-8",
    }
    user = testpath/"user"
    output = "".b
    status = nil
    PTY.spawn(env, bin/"angband-ru", "-du=#{user}", "-mgcu", "-n", "-uTest") do |r, w, pid|
      # Read the output for up to SECONDS.
      read_for = lambda do |seconds|
        deadline = Time.now + seconds
        while (left = deadline - Time.now).positive?
          break unless r.wait_readable(left)

          output << r.readpartial(4096)
        end
      rescue EOFError, Errno::EIO
        nil
      end
      # Send KEY every 2 seconds until the screen shows TEXT (UTF-8).
      press_until = lambda do |key, text|
        Timeout.timeout(90) do
          until output.include?(text.b)
            w.write(key)
            read_for.call(2)
          end
        end
      end
      begin
        read_for.call(2)
        press_until.call("\e", "Женский")
        Timeout.timeout(60) do
          until (status = Process.wait2(pid, Process::WNOHANG)&.last)
            w.write("\C-x")
            read_for.call(1)
          end
        end
      ensure
        unless status
          Process.kill("KILL", pid)
          Process.wait(pid)
        end
      end
    end
    assert_predicate status, :success?
    # The title screen, the menu of the sexes: Russian text in UTF-8.
    assert_includes output, "Нажмите любую клавишу".b
    assert_includes output, "Мужской".b
    # Everything that the game writes is in the user directory: a data
    # cache for each file of lib/edit, and the directories of the
    # savefiles, the high scores and the bones files.
    edit = (pkgshare/"lib/edit").glob("*.txt")
    assert_equal 13, edit.size
    edit.each { |f| assert_path_exists user/"data/#{f.basename(".txt")}.raw" }
    %w[save apex bone].each { |d| assert_predicate user/d, :directory? }
  end
end
