# Publishing a release of angband-ru

This is for the person who publishes Angband 3.0.5r-utf8 (the package
name is `angband-ru`): what to put where, step by step.  The scripts of
the repository prepare every file, but they never upload anything,
create accounts or push to any server; all of that is done by hand, as
described here.  How the files are built is in `BUILDING.md`.

Contents:

- What is published where
- 1. Decide what to publish (the git history shows the author)
- 2. Choose the addresses and the maintainer
- 3. Make the release files
- 4. The repository, the tag and the release
- 5. Check the release
- 6. The AUR package
- 7. The Homebrew tap
- 8. Checks after publishing
- 9. The next version


## What is published where

| What | Where | Made by |
|---|---|---|
| the source tarball `angband-ru-3.0.5r-utf8.tar.gz` | the release, at `URL-BASE/3.0.5r-utf8/angband-ru-3.0.5r-utf8.tar.gz` | `make-release.sh`, in `dist/` |
| the packages `.pkg`, `.deb`, `.rpm`, `.src.rpm` and `SHA256SUMS` | the release, next to the tarball | `make-release.sh`, in `dist/` |
| `PKGBUILD` and `.SRCINFO` | the git repository `angband-ru` of the AUR | `make-release.sh`, in `dist/release/aur/` |
| `Formula/angband-ru.rb` | a git repository `homebrew-<name>` (the tap) | `make-release.sh`, in `dist/release/homebrew-tap/` |

The AUR package and the Homebrew formula build the game on the machine
of the user from the published tarball: makepkg and brew download it
from its address and check its SHA-256.  So the tarball must be
published first, at exactly that address, with exactly the bytes that
`make-release.sh` made; then the recipes.  The Fedora spec file,
`dist/release/fedora/angband-ru.spec`, is in the `.src.rpm`; it need
not be published by itself.


## 1. Decide what to publish (the git history shows the author)

**Every commit of this repository carries the name and the e-mail
address of its author and committer: those of the account that made
the commits on the machine where the work was done.**  Publishing the
git repository (a push to GitHub or anywhere else) makes this name and
address public, in every commit, for good: copies and forks keep them.
See what they are:

```
git log --format='%an <%ae> | %cn <%ce>' | sort | uniq -c
```

(This file does not name them on purpose: it is in the tarball, which
is published.)  The release tarball does not have this problem: it is
made by `git archive` and has only the files of one revision and the id
of its commit (a hash; `gzip -dc angband-ru-3.0.5r-utf8.tar.gz | git
get-tar-commit-id` shows it), no author.  The packages have the
maintainer given to `make-release.sh` (see step 2), not the author of
the commits.

Choose one of these ways before anything is pushed:

1. **Publish only the release files.**  No git history is published:
   the release holds the tarball and the packages, and the source is
   the tarball.  On GitHub a release belongs to a repository, so make
   a repository with only a `README` (written and committed under the
   name you want to show), and attach the files to a release of it
   (step 4).  The tag of that release names a commit of that
   repository, not of this one; that is fine, as the addresses use only
   the name of the tag.
2. **Publish the history with another author, in a new copy.**  Make a
   new clone and rewrite the author and committer of every commit
   there, for example with `git filter-repo --mailmap FILE` (git
   filter-repo is a separate tool) and a mailmap line such as
   `Your Name <you@example.org> <old@address>`, with the address that
   the `git log` command above shows.  Check
   the result with the `git log` command above, and also the messages
   of the commits (`git log --format=%B | sort -u | less`).  Rewriting
   changes the id of every commit, so make the release files in the new
   copy (step 3), not here: the tarball carries the id of its commit,
   and with it its SHA-256 changes.  Do not rewrite this repository
   itself.
3. **Publish one new commit.**  Start a new repository from the files of
   the revision, without the history:

   ```
   mkdir ../angband-ru-public && git archive HEAD | tar -x -C ../angband-ru-public
   cd ../angband-ru-public && git init -b main && git add -A
   git -c user.name='Your Name' -c user.email='you@example.org' commit -m 'Angband 3.0.5r-utf8'
   ```

   and make the release files there (step 3).  `BUILDING.md` and the
   tests work the same in such a copy.
4. **Publish this repository as it is**, if the name and address may be
   public.

Whichever way: set `user.name` and `user.email` (`git config`) of the
repository that you publish to the identity you want for new commits,
and run `make-release.sh` in the repository that you publish (or, for
the first way, here), from the commit that the tag will name.


## 2. Choose the addresses and the maintainer

`make-release.sh` takes three values; they go into the recipes and the
packages, while the templates in git keep their placeholders
(`example.invalid`):

- `--url-base URL`: the tarball is downloaded from
  `URL/<version>/<tarball>`, that is
  `URL/3.0.5r-utf8/angband-ru-3.0.5r-utf8.tar.gz`.  The address of a
  file of a GitHub release is
  `https://github.com/USER/REPO/releases/download/<tag>/<file>`, so
  with `--url-base https://github.com/USER/angband-ru/releases/download`
  the tag **must be `3.0.5r-utf8`**, exactly the version: not
  `v3.0.5r-utf8` or anything else.  Forgejo and Gitea (Codeberg, for
  example) have the same scheme.  Any other HTTPS server works too if
  the file can be put at `URL/3.0.5r-utf8/angband-ru-3.0.5r-utf8.tar.gz`.
- `--homepage URL`: the home page of the game, for example
  `https://github.com/USER/angband-ru` (it is in the `.rpm`, the
  PKGBUILD and the formula).
- `--maintainer "NAME <ADDRESS>"`: the maintainer of the packages.  It
  is public: the `Maintainer` field and the changelog of the `.deb`,
  the `Packager` and the changelog of the `.rpm`, the `# Maintainer:`
  line of the PKGBUILD (the AUR also shows your account name).  The
  formula names no maintainer, and the `.pkg` has no such field.  Use
  an address that you want to be public (see step 1).

The values must not contain quotes, `$`, `` ` ``, `\` or `%`, and the
addresses no spaces.


## 3. Make the release files

On a Mac with Apple silicon, with GCC from Homebrew (`gcc-16`) for the
`.pkg` and Docker for the rest (Colima is enough; see `BUILDING.md`),
from the top of the repository that you publish, with every change
committed:

```
packaging/release/make-release.sh \
    --url-base https://github.com/USER/angband-ru/releases/download \
    --homepage https://github.com/USER/angband-ru \
    --maintainer 'Your Name <you@example.org>'
```

It makes the tarball of `HEAD` (`--rev REV` another revision), renders
the recipes, builds all the packages from that revision and writes
`dist/SHA256SUMS`; see "The release script" in `BUILDING.md`.  On Apple
silicon the x86_64 and amd64 packages and the `.SRCINFO` are made under
emulation, so the whole run takes half an hour or more.  A step that
fails (the emulation crashes the compiler now and then) is tried again
by running the same command again: the steps that are done are kept.
The end of the output must say `the release is complete`, and must not
say `placeholders`.  It lists the files to upload:

```
dist/angband-ru-3.0.5r-utf8.tar.gz
dist/angband-ru-3.0.5r-utf8-macos-arm64.pkg
dist/angband-ru_3.0.5r-utf8-1_amd64.deb
dist/angband-ru_3.0.5r-utf8-1_arm64.deb
dist/angband-ru-3.0.5r_utf8-1.fc44.aarch64.rpm
dist/angband-ru-3.0.5r_utf8-1.fc44.src.rpm
dist/angband-ru-3.0.5r_utf8-1.fc44.x86_64.rpm
dist/SHA256SUMS
```

and the recipes: `dist/release/aur/PKGBUILD`, `dist/release/aur/.SRCINFO`
and `dist/release/homebrew-tap/Formula/angband-ru.rb`.  Do not upload
`dist/.release/` (the state and the logs of the script).

The packages can be tested before they are published, with the scripts
of `BUILDING.md` (from the same commit: they compare the packages with
the files of the working tree): `packaging/macos/test-pkg.sh`,
`packaging/ubuntu/test-deb.sh`, `packaging/fedora/test-rpm.sh` and
`packaging/arch/test-arch.sh` (which builds the rendered PKGBUILD with
the tarball in `dist/`, without downloading it).

Then tag the revision of the release (the one that the script names
at its start) in the repository that you publish:

```
git tag -a 3.0.5r-utf8 -m 'Angband 3.0.5r-utf8'
```


## 4. The repository, the tag and the release

With GitHub (the web pages, or the `gh` command line tool):

1. Create a public repository `USER/angband-ru` ("New repository" on
   github.com, or `gh repo create USER/angband-ru --public`).
2. Push what you decided to publish in step 1, and the tag:

   ```
   git remote add origin git@github.com:USER/angband-ru.git
   git push origin main
   git push origin 3.0.5r-utf8
   ```

   For the first way of step 1 push only the repository with the
   `README`, and its tag `3.0.5r-utf8`.
3. Create the release of the tag `3.0.5r-utf8` ("Releases", "Draft a
   new release"), and attach the eight files of step 3: the tarball made
   by `make-release.sh`, the `.pkg`, the two `.deb`, the three `.rpm` and
   `SHA256SUMS`.  With `gh`:

   ```
   gh release create 3.0.5r-utf8 --title 'Angband 3.0.5r-utf8' \
       --notes-file NOTES.md \
       dist/angband-ru-3.0.5r-utf8.tar.gz dist/angband-ru-3.0.5r-utf8-macos-arm64.pkg \
       dist/angband-ru_3.0.5r-utf8-1_*.deb dist/angband-ru-3.0.5r_utf8-1.fc44.*.rpm \
       dist/SHA256SUMS
   ```

GitHub adds "Source code (zip)" and "Source code (tar.gz)" to every
release by itself.  These are not the release tarball: their top
directory and their bytes are different, and GitHub does not promise
that the bytes stay the same.  The recipes check the SHA-256 of the
tarball of `make-release.sh`, so it must be attached as a file; say in
the notes that it is the source.  Notes could also say what the
packages are for (the sections "Установка ..." of `readme.txt`), that
the `.pkg` is not signed (see `readme.txt`), and how to check the
files: `shasum -a 256 -c --ignore-missing SHA256SUMS` on macOS,
`sha256sum -c --ignore-missing SHA256SUMS` on Linux, in the directory
of the downloaded files.

Never replace a file of a published release with other bytes under
the same name: the recipes in the AUR and the tap would then fail
their check of the SHA-256, and anyone who checked the old file would
have a different one.  A fix is a new version (step 9).


## 5. Check the release

Before the recipes are published, download the tarball from its
address and compare it with the file that was made:

```
mkdir /tmp/check && cd /tmp/check
curl -fLO https://github.com/USER/angband-ru/releases/download/3.0.5r-utf8/angband-ru-3.0.5r-utf8.tar.gz
shasum -a 256 angband-ru-3.0.5r-utf8.tar.gz
grep 'angband-ru-3.0.5r-utf8.tar.gz' /path/to/dist/SHA256SUMS
grep sha256sums /path/to/dist/release/aur/PKGBUILD
```

The three SHA-256 must be the same.  Download the other files too (or
the whole release, `gh release download 3.0.5r-utf8`) and run
`shasum -a 256 -c SHA256SUMS` there: every line must say `OK`.


## 6. The AUR package

The AUR (Arch User Repository) keeps only the recipe; users build the
package with makepkg (see "The AUR package" in `BUILDING.md`).  Read
the AUR submission guidelines first:
<https://wiki.archlinux.org/title/AUR_submission_guidelines>.

1. Make an account: <https://aur.archlinux.org/register>.
2. Make an SSH key for it and give the public key in "My Account" on
   the AUR web site:

   ```
   ssh-keygen -t ed25519 -f ~/.ssh/aur
   cat ~/.ssh/aur.pub
   ```

   and in `~/.ssh/config`:

   ```
   Host aur.archlinux.org
       IdentityFile ~/.ssh/aur
       User aur
   ```

3. Check that no package `angband-ru` is there yet
   (<https://aur.archlinux.org/packages/angband-ru>), then clone its
   repository; for a new name it is empty, and the package is created
   by the first push:

   ```
   git clone ssh://aur@aur.archlinux.org/angband-ru.git aur-angband-ru
   cp dist/release/aur/PKGBUILD dist/release/aur/.SRCINFO aur-angband-ru/
   cd aur-angband-ru
   git add PKGBUILD .SRCINFO
   git commit -m 'Initial import: angband-ru 3.0.5r_utf8-1'
   git push origin HEAD:master
   ```

   The AUR takes only the branch `master`.  Every commit must have both files,
   and `.SRCINFO` must be that of the PKGBUILD (it is: `make-release.sh`
   made it with `makepkg --printsrcinfo`).  Do not add other files.
4. The package page, <https://aur.archlinux.org/packages/angband-ru>,
   shows it; users install it with `yay -S angband-ru` or with
   `git clone https://aur.archlinux.org/angband-ru.git` and `makepkg
   -si` (see `readme.txt`).


## 7. The Homebrew tap

A tap is a git repository of formulae.  For `brew tap USER/NAME` it
must be `github.com/USER/homebrew-NAME`, for example
`USER/homebrew-angband-ru`, with the formula in `Formula/`.

1. Create a public repository `USER/homebrew-angband-ru` on GitHub.
2. Put the content of `dist/release/homebrew-tap/` into it and push:

   ```
   git clone git@github.com:USER/homebrew-angband-ru.git
   cp -R dist/release/homebrew-tap/. homebrew-angband-ru/
   cd homebrew-angband-ru
   git add Formula/angband-ru.rb
   git commit -m 'angband-ru 3.0.5r-utf8'
   git push -u origin HEAD:main
   ```

   A `README` that says how to install is a good idea (below).
3. Users install with the full name of the formula:

   ```
   brew tap USER/angband-ru
   brew install USER/angband-ru/angband-ru
   ```

   Homebrew 7 loads the formulae of a tap that is not official only when
   they are trusted.  `brew install` with the full name
   `USER/angband-ru/angband-ru` trusts the formula by itself; otherwise
   `brew trust --formula USER/angband-ru/angband-ru` (or `brew trust
   --tap USER/angband-ru` for the whole tap) does it.  `readme.txt` tells
   the players this.  A tap that is not on GitHub is added with its
   address: `brew tap USER/angband-ru https://host/path/homebrew-angband-ru.git`.


## 8. Checks after publishing

- **The tarball**: downloaded from its address, the same SHA-256 as in
  `dist/SHA256SUMS`, the PKGBUILD and the formula (step 5).
- **The packages**: `shasum -a 256 -c SHA256SUMS` in the directory of
  the downloaded release files; then install them as `readme.txt` says,
  where you can: `sudo apt install ./angband-ru_3.0.5r-utf8-1_amd64.deb`
  on Ubuntu 22.04 or newer, `sudo dnf install
  ./angband-ru-3.0.5r_utf8-1.fc44.x86_64.rpm` on Fedora 44 or newer, the
  `.pkg` on a Mac (downloaded through a browser, so that Gatekeeper asks
  as it will ask the players).
- **The AUR package**, on Arch Linux (or in a container of
  `archlinux`, with the network) as an ordinary user:

  ```
  git clone https://aur.archlinux.org/angband-ru.git
  cd angband-ru
  makepkg -si
  angband-ru
  ```

  makepkg must download the tarball and say `Passed` for its SHA-256.
- **The formula**, on a Mac with Homebrew:

  ```
  brew tap USER/angband-ru
  HOMEBREW_NO_AUTO_UPDATE=1 brew install --build-from-source USER/angband-ru/angband-ru
  brew test USER/angband-ru/angband-ru
  brew audit --strict USER/angband-ru/angband-ru
  angband-ru
  ```

  brew must download the tarball and build it.  `brew audit` must not
  complain about the home page now that it is a real one (the first
  `brew test` and `brew audit` install the Ruby gems they need).  On a
  Mac where the `.pkg` is installed too, `angband-ru` runs the one that
  comes first in `PATH` (see "The Homebrew formula" in `BUILDING.md`).
  Remove it again with `brew uninstall angband-ru` and `brew untap
  USER/angband-ru` if you only tried.


## 9. The next version

Every release has a new version and a new tarball; a published file is
never replaced (step 4).  The version of the game is `VERSION_LABEL` in
`src/defines.h`; the scripts take it from there and check that the
recipes agree.  For a version such as `3.0.5r-utf8.1` (in the RPM and
the PKGBUILD `3.0.5r_utf8.1`, which sorts after `3.0.5r_utf8`; see "The
versions in the packages" in `BUILDING.md`):

1. Make the changes, and change the version in:
   - `src/defines.h` (`VERSION_LABEL`);
   - `packaging/ubuntu/changelog`: a new entry at the top, version
     `3.0.5r-utf8.1-1`, with the date (`date -R`);
   - `packaging/fedora/angband-ru.spec`: `%global srcversion`,
     `Version`, `Release: 1%{?dist}`, and a new `%changelog` entry at the
     top (its name may stay the placeholder: `make-release.sh` puts the
     maintainer into every entry with the placeholder);
   - `packaging/arch/PKGBUILD`: `pkgver`, and `pkgrel=1`;
   - `packaging/homebrew/angband-ru.rb`: `version`, and the end of `url`
     (`/3.0.5r-utf8.1/angband-ru-3.0.5r-utf8.1.tar.gz`);
   - the version shown to the players in `readme.txt`,
     `lib/file/news.txt` and `history.txt` (a new section), and in the
     names of the packages in `readme.txt`.

   Commit, and run the tests of `BUILDING.md`.
2. Make the release files (step 3; `make-release.sh` starts afresh for
   a new revision), tag the commit with the new version, and publish
   the release with its files (step 4) and check it (step 5).
3. The AUR: copy the new `PKGBUILD` and `.SRCINFO` into the clone of
   step 6, `git commit -m 'Update to 3.0.5r_utf8.1-1'`, `git push`.
   Users get it with `yay -Syu` or `git pull` and `makepkg -si`.
4. The tap: copy the new `Formula/angband-ru.rb` into the clone of step
   7, commit and push.  Users get it with `brew upgrade angband-ru`.
5. The checks of step 8.

If only the recipe of one package must change, and not the game,
publish that recipe with a new revision of the package (`pkgrel=2` in
the PKGBUILD, `revision 1` in the formula) for the same tarball: edit
the published copy in its repository, and run `makepkg
--printsrcinfo > .SRCINFO` for the AUR.  Then make the same change in
the template in git, for the next version.
