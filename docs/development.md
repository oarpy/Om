# Developing and releasing OM

## Tools

| Tool | Needed for |
|---|---|
| `bash` 4.4+, GNU coreutils | running OM |
| `shellcheck`, `bats` 1.5+ | `make lint`, `make test` |
| `git`, GNU `tar`, `gzip`, `openssl` | `make build` and the release tests |
| `go`, Qt's `qmllint`, `jq` | `make shell-check` (the Oms shell and omctl) |
| `pacman` | `make check-packages` |

```bash
sudo pacman -S --needed shellcheck bats go jq
```

## Everyday commands

| Command | What it does |
|---|---|
| `make run` | start OM from the source tree |
| `make lint` | `bash -n` and ShellCheck on every shell source |
| `make test` | the bats suites: `tests/core`, `omi`, `oms`, `integration` |
| `make check` | lint and test |
| `make shell-check` | build, vet and test the Oms shell backend and omctl |
| `make check-packages` | check that the packages OM installs exist |
| `make build` | build an unsigned release into `dist/` |

`scripts/test.sh tests/core/release.bats` runs one file.

## Rules the tests enforce

- OMI and OMS never reference each other, and modules use only the shared
  layer (`core/lib`, `core/tui`). See `tests/integration/independence.bats`.
- No test touches the host: every test runs with its own `HOME`, and
  `pacman`, `sudo`, `curl`, `go` and `lsblk` are replaced by test doubles
  in `tests/fixtures`. Installing and updating OM are tested below a
  staging root (`OM_INSTALL_ROOT`).
- Commands that change the system go through `om::exec::run`, so they are
  logged and can be shown with a dry run instead of executed.

Conventions for Bash, the TUI and error handling are in
[architecture.md](architecture.md) and in `CLAUDE.md`.

## Versions

- `VERSION` holds OM's version, `MAJOR.MINOR.PATCH`. It is the version of
  a release.
- Each module has its own version in its `module.conf`, and the Oms shell
  and omctl have theirs (`modules/oms/shell/version`,
  `modules/oms/omctl/VERSION`). They change only when that part changes.
- `CHANGELOG.md` must have a `## [<version>]` section for the version in
  `VERSION`; a build is refused without it.

## Releasing

### Once: create the release key

OM's releases are signed with an Ed25519 key. Its public half is part of
the repository; its private half must never be.

1. Create the private key outside the repository. OpenSSL asks for a
   passphrase to encrypt it:

   ```bash
   openssl genpkey -algorithm ed25519 -aes-256-cbc -out ~/om-release.key
   ```

2. Write its public half into the repository and commit it:

   ```bash
   mkdir -p shared/keys && openssl pkey -in ~/om-release.key -pubout -out shared/keys/release.pub
   ```

Keep the private key and its passphrase somewhere safe and backed up.
Every installed OM accepts only updates signed with it:

- If the key is lost, no installed copy can be updated; users have to
  install again with an installer that carries a new key.
- To replace the key, publish one release signed with the old key that
  carries the new `shared/keys/release.pub`, and sign later releases with
  the new key. A copy that skips that release has to be installed again.

`scripts/build.sh` refuses a signing key that is inside the repository,
and refuses to sign when the key is not the private half of
`shared/keys/release.pub`.

### Each release

1. Set the new version in `VERSION` and move the entries of
   `## [Unreleased]` in `CHANGELOG.md` under `## [<version>]`.
2. Run `make check` and `make shell-check`.
3. Commit. A release is built only from a tree without uncommitted
   changes.
4. Build and sign:

   ```bash
   scripts/build.sh --key ~/om-release.key
   ```

5. Publish the contents of `dist/`:

   | File | Publish as |
   |---|---|
   | `om-<version>.tar.gz` | `<release_url>/om-<version>.tar.gz` |
   | `release.conf` | `<release_url>/release.conf` |
   | `release.conf.sig` | `<release_url>/release.conf.sig` |
   | `install.sh` | `https://www.oarpy.com/om` |

   `<release_url>` is the `release_url` setting in `config/defaults.conf`:
   `https://www.oarpy.com/om`. On the server all four files go into
   one folder, `om/`, at the root of the `www.oarpy.com` site (see
   [Hosting](#hosting)).

   Upload the archive before the manifest, so the manifest never names an
   archive that is not there yet. Keep the archives of earlier releases.

6. Tag the commit (`git tag v<version>`).

### Publishing from GitHub

Steps 4 and 5 can run on GitHub instead of on your machine
(`.github/workflows/release.yml`). Pushing a tag does the whole release:

```bash
git tag v0.8.0 && git push origin v0.8.0
```

The workflow, in the `release` environment:

1. checks that the tag is `v` plus the content of `VERSION`, and that the
   tagged commit is in `main`
2. runs `make check` and `make shell-check`
3. builds and signs with `scripts/build.sh`; the key is written to the
   runner's temporary directory and removed at the end
4. runs `scripts/publish.sh --dry-run`, then `scripts/publish.sh`:
   it verifies the signature with `shared/keys/release.pub`, refuses a
   version that is not newer than the published one, uploads (archive first)
   and reads the manifest and the installer back from the site

`scripts/publish.sh` also works by hand: after step 4,
`OM_FTP_USER=… OM_FTP_PASSWORD=… scripts/publish.sh` (add `--dry-run` to
check without uploading).

`.github/workflows/ci.yml` runs `make check` and an unsigned build on every
pull request and every push to `main`. It uses no secrets.

#### One-time setup (repository settings)

The signing key decides what every user's `curl … | bash` and `om update`
installs, so these settings are part of the release process, not an extra:

1. **Environment.** *Settings → Environments → New environment*, named
   `release`.
   - *Required reviewers*: you (and anyone else who may approve a release).
     Every release then waits for an approval before it can touch a secret.
   - *Deployment branches and tags*: only tags matching `v*`.
2. **Secrets of that environment** (not repository secrets, so no other
   workflow can read them):

   | Secret | Value |
   |---|---|
   | `OM_RELEASE_KEY` | the whole PEM of the Ed25519 private key whose public half is `shared/keys/release.pub` |
   | `OM_RELEASE_KEY_PASSPHRASE` | its passphrase, if you created it with one (as step "Once: create the release key" suggests); leave it out for an unprotected key |
   | `OM_FTP_USER` | the hosting plan's FTP user |
   | `OM_FTP_PASSWORD` | that user's password |

3. **Protect the tags.** *Settings → Rules → Rulesets*: a ruleset for tags
   `v*` that restricts creation, updates and deletion to the maintainers.
4. **Protect `main` and `.github/`.** Require pull requests for `main`, and
   add a `CODEOWNERS` rule for `/.github/` so a workflow cannot change
   without a maintainer's review.

What this does and does not protect: a person who can push a tag still needs
a reviewer's approval to run the release, and the key is available only to
runs from `v*` tags. Anyone who can **change the workflow on a tag** can make
it print the key, so keep step 3 and 4 strict. If you suspect the key leaked,
replace the key as described in [Once: create the release key](#once-create-the-release-key)
and remove the secrets.

The actions in the workflows are referenced by tag (`actions/checkout@v4`,
`actions/setup-go@v5`). For stricter control, replace the tags with the
commit SHAs they point to, and let Dependabot update them.

### What a build contains

- `om-<version>.tar.gz` holds the tracked files under the paths listed in
  `core/release/contents.list`, inside one directory `om-<version>/`.
  Tests, scripts and the `Makefile` are not part of a release.
- The archive is reproducible: owner, permissions, order and timestamps
  are normalized, so the same commit gives the same bytes on any machine.
  Its timestamp is the commit's, or `SOURCE_DATE_EPOCH` when set.
- `release.conf` is the manifest: format, version, archive name and the
  archive's SHA-256. Only the manifest is signed.
- `install.sh` is `bootstrap/install.sh` with the release key written into
  it. The copy in the repository has no key and refuses to run.

How these files are verified on the user's side is described in
[architecture.md](architecture.md#what-makes-a-release-trusted).

### Hosting

`www.oarpy.com` is served by a shared Apache hosting plan, from its
`/public/` folder. The installer has to answer at `/om` and the release
files at `/om/...`, and `om` cannot be a file and a folder at once, so the
installer is the index of the folder:

```text
/public/
└── om/
    ├── .htaccess            DirectoryIndex install.sh
    ├── install.sh
    ├── release.conf
    ├── release.conf.sig
    └── om-<version>.tar.gz
```

`.htaccess` is uploaded once and holds one line:

```apache
DirectoryIndex install.sh
```

The server redirects `/om` to `/om/`, which `curl -fsSL` follows. The
installer and `om update` accept only https, so the address must stay on
`www.oarpy.com`, the one name the hosting serves with a valid certificate:
`https://oarpy.com` without `www` does not answer with it. Moving to
another name, such as a subdomain, needs a certificate for it first; then
it is a change of `release_url` and of the address in
`bootstrap/install.sh`, published in a release.

Files are uploaded over FTP with TLS, from the folder that holds the build
(`dist/`). `curl` asks for the password of the hosting plan's FTP user,
which is set in the hosting panel and is not the panel's own password:

```bash
curl --fail-early --ssl-reqd --user '<ftp-user>' \
     -T '{om-<version>.tar.gz,release.conf.sig,release.conf,install.sh}' \
     ftp://ftp.dondominio.com/public/om/
```

The files go in that order, the archive first. The server is named
`ftp.dondominio.com` because its certificate is valid for that name only.

After publishing, check from any machine:

```bash
curl -fsSL https://www.oarpy.com/om | head -n 3
```

```bash
curl -fsS https://www.oarpy.com/om/release.conf
```

The first prints the top of the installer, the second the manifest of the
release just published.

### Not decided yet

- **License.** The repository has no top-level `LICENSE`. The Oms shell
  and omctl are AGPL-3.0 and a release contains them, with their `LICENSE`
  and `NOTICE` files. `contents.list` already includes a top-level
  `LICENSE`, so it ships as soon as it exists.
