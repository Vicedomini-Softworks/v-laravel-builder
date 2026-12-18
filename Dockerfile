# CI image for the Laravel/Lumen projects of the Vicedomini Cloud monorepo: what
# `setup-php` + `setup-node` give a GitHub runner, preinstalled, so a Jenkins pod
# starts testing immediately instead of installing PHP extensions on every build.
#
#   PHP (CLI)  + the extensions Laravel and our projects need
#   Composer 2 + Node.js (glibc build: package-lock.json pins -gnu native binaries)
#   git, unzip, poppler-utils (vcloud-billing's PDF text-extraction tests)
#   a headless JRE + veraPDF 1.30.3 (vcloud-billing's `pdfa` group: PDF/A-3b)
ARG PHP_VERSION=8.5.14
FROM php:${PHP_VERSION}-cli-bookworm

ARG NODE_MAJOR=22
ARG VERAPDF_VERSION=1.30.3
ARG VERAPDF_INSTALLER_SHA256=b512bf24945503a33fc10738ecffc1f2dccaaf8593a448e94ee9ac86a9559a59

LABEL org.opencontainers.image.title="v-laravel-builder" \
      org.opencontainers.image.description="PHP + Composer + Node CI image for Laravel projects" \
      org.opencontainers.image.source="https://github.com/Vicedomini-Softworks/v-laravel-builder" \
      org.opencontainers.image.licenses="UNLICENSED"

ENV COMPOSER_ALLOW_SUPERUSER=1 \
    COMPOSER_HOME=/composer \
    COMPOSER_NO_INTERACTION=1 \
    PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD=1

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        ca-certificates curl git openjdk-17-jre-headless poppler-utils unzip xz-utils \
    && rm -rf /var/lib/apt/lists/*

# What the official image lacks of what Laravel needs (ctype, curl, dom, fileinfo, filter,
# hash, mbstring, openssl, pcre, pdo, pdo_sqlite, session, sodium, tokenizer, xml, ... are
# built in), plus xsl for vcloud-billing's FatturaPA stylesheet checks, pcov, the
# code-coverage driver (idle until PHPUnit/Pest is run with --coverage*), and rdkafka for
# vcloud-auth's Kafka consumer of VCLOUD VERIFY case events (VCLD-931).
ADD https://github.com/mlocati/docker-php-extension-installer/releases/latest/download/install-php-extensions /usr/local/bin/install-php-extensions
RUN chmod +x /usr/local/bin/install-php-extensions \
    && install-php-extensions @composer \
        bcmath exif gd intl opcache pcntl pcov pdo_mysql pdo_pgsql rdkafka redis sockets xsl zip

# The official image ships no php.ini, so PHP would run with memory_limit=128M and
# PHPStan dies. setup-php runs the CLI unlimited; the container's own limit is the cap.
RUN echo 'memory_limit=-1' > "$PHP_INI_DIR/conf.d/zz-memory-limit.ini"

# Newest Node ${NODE_MAJOR}.x, checked against nodejs.org's published checksums.
RUN set -eux; \
    base="https://nodejs.org/dist/latest-v${NODE_MAJOR}.x"; \
    case "$(dpkg --print-architecture)" in amd64) arch=x64 ;; arm64) arch=arm64 ;; *) exit 1 ;; esac; \
    tarball="$(curl -fsSL "$base/SHASUMS256.txt" | awk -v a="linux-$arch.tar.xz" '$2 ~ a"$" {print $2}')"; \
    curl -fsSLO "$base/$tarball"; \
    curl -fsSL "$base/SHASUMS256.txt" | grep " $tarball\$" | sha256sum -c -; \
    tar -xJf "$tarball" -C /usr/local --strip-components=1; \
    rm "$tarball"; \
    node --version; npm --version

# veraPDF (https://verapdf.org) is the PDF Association's reference PDF/A validator: the
# `pdfa` group of vcloud-billing's tests runs `verapdf --flavour 3b --format xml` on the
# Factur-X PDF it generates, and skips itself when the `verapdf` launcher is not on the
# PATH. The JRE is bookworm's headless OpenJDK 17: no X11 libraries, and pinned, so a
# Debian default-JDK bump cannot change the runtime under the validator (veraPDF
# 1.30.3's own classes target 17; only its multi-release Jackson entries go higher).
#
# veraPDF is GPLv3+/MPL-2.0 and is a *test-only* tool: it must never be copied into a
# production image. vcloud-billing validates PDF/A here, not at request time.
#
# Version pinned to 1.30.3 — the one VCLD-425 verified the Factur-X converter against.
# Maven Central stops at 1.28.2, so the artifact is software.verapdf.org's installer
# zip, checksum-verified. That installer is IzPack and wants a JDK plus a console or
# GUI; all this image needs is the CLI jar it carries as one IzPack pack, so `unzip -p`
# takes it out directly and a small launcher replaces the one it would generate.
RUN set -eux; \
    curl -fsSL -o /tmp/verapdf.zip \
        "https://software.verapdf.org/releases/1.30/verapdf-greenfield-${VERAPDF_VERSION}-installer.zip"; \
    echo "${VERAPDF_INSTALLER_SHA256}  /tmp/verapdf.zip" | sha256sum -c -; \
    install -d /opt/verapdf/bin; \
    unzip -q /tmp/verapdf.zip -d /tmp/verapdf; \
    unzip -p /tmp/verapdf/verapdf-greenfield-*/verapdf-izpack-installer-*.jar \
        'resources/packs/pack-veraPDF CLI' > "/opt/verapdf/bin/cli-${VERAPDF_VERSION}.jar"; \
    printf '%s\n' \
        '#!/bin/sh' \
        '# veraPDF validation CLI: the jar its own installer would have installed, run' \
        '# with the options its generated launcher used (the export is for signed PDFs;' \
        '# the classpath glob is expanded by java itself).' \
        'exec java -Dfile.encoding=UTF8 -XX:+IgnoreUnrecognizedVMOptions \' \
        '    -Dapp.name="VeraPDF validation CLI" \' \
        '    --add-exports=java.base/sun.security.pkcs=ALL-UNNAMED \' \
        '    -classpath "/opt/verapdf/bin/*" \' \
        '    org.verapdf.apps.GreenfieldCliWrapper "$@"' \
        > /usr/local/bin/verapdf; \
    chmod 0755 /usr/local/bin/verapdf; \
    rm -rf /tmp/verapdf /tmp/verapdf.zip; \
    verapdf --version | grep -Fx "veraPDF ${VERAPDF_VERSION}"

# The Jenkins workspace is checked out by another container, as another user.
RUN git config --system --add safe.directory '*'

WORKDIR /workspace
