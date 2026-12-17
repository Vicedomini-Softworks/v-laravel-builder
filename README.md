# v-laravel-builder

CI image for the Laravel and Lumen projects of Vicedomini Cloud: PHP 8.5 (CLI) with the extensions Laravel needs, Composer 2, Node.js 22, git, poppler-utils, a headless JRE and veraPDF. It replaces the per-build `setup-php` / `setup-node` work on the Jenkins Kubernetes agents.

```
ghcr.io/vicedomini-softworks/v-laravel-builder:8.5-r3
```

Tags: `8.5-r3` (what the project workflows pin), `8.5` (PHP version), `latest`, and `sha-<commit>` for a reproducible build.

## Contents

| | |
|---|---|
| PHP | `php:8.5.14-cli-bookworm` + `bcmath exif gd intl opcache pcntl pcov pdo_mysql pdo_pgsql redis sockets xsl zip`; `memory_limit=-1` |
| Composer | 2.x, `COMPOSER_ALLOW_SUPERUSER=1` |
| Node.js | newest 22.x, glibc build, checksum-verified |
| Tools | `git` (with `safe.directory '*'`), `unzip`, `pdftotext`/`pdftoppm`/`pdfdetach` (poppler-utils), `java` (OpenJDK 17, headless), `verapdf` 1.30.3 |

Not in the image: a Docker daemon, so it cannot build images.

## veraPDF and the JRE

`verapdf` is the PDF Association's reference PDF/A validator, on the `PATH` as a
launcher over `/opt/verapdf/bin/cli-1.30.3.jar`. vcloud-billing's `pdfa` test group
uses it (`--flavour 3b --format xml`) to check the Factur-X PDFs it generates, and
skips itself where the launcher is absent.

- **Test-only tool.** veraPDF is GPLv3+/MPL-2.0: it belongs in this CI image and must
  never be copied into a production image.
- **Version pinned to 1.30.3**, the one the converter was verified against, and the
  download is checksum-verified at build time (`VERAPDF_INSTALLER_SHA256`). Maven
  Central stops at 1.28.2, so the source is the installer zip under
  `software.verapdf.org/releases/1.30/`; the CLI jar it carries is extracted with
  `unzip -p` and installed by hand, without running the IzPack installer.
- **OpenJDK 17 headless**, pinned rather than `default-jre-headless` so a Debian
  default-JDK bump cannot change the runtime under the validator; no X11 libraries.
  The JRE is also what the Saxon-based schematron groups need — they additionally want
  the Saxon-HE jars and the Peppol bundle, fetched by
  `php artisan edi:validation-artefacts:fetch`.

## Build

`.github/workflows/image.yml` builds the image, smoke-tests it (versions, `java` and `verapdf`, every extension listed above, unlimited `memory_limit`) and pushes it to GHCR. It runs on a push to `main` that touches the `Dockerfile` or the workflow, weekly (base-image and security updates) and on demand. It has no `pull_request` trigger on purpose: the repository is public and the job holds a package-write token.

The package must be public for the cluster to pull it without credentials: *Package settings → Change visibility* after the first push, if GitHub did not already make it public.

## Adding an extension

Add it to the `install-php-extensions` line in the `Dockerfile` and to the loop in the smoke-test step, then push to `main`.
