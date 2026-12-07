# Copyright (C) 2026  Henrique Almeida <me@h3nc4.com>
#
# This file is part of dev-base.
#
# This program is free software: you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation, either version 3 of the License, or
# (at your option) any later version.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with this program.  If not, see <https://www.gnu.org/licenses/>.

################################################################################
FROM docker.io/library/debian:13@sha256:9c6e381421d0f48d1b8133e573f33c185ee16cbf505eda9c4a8a4791b25ea8a6 AS base

# One name for every repository, so a prebuilt base can bake the user it creates.
ARG USER="dev"
ARG UID="1000"
ARG GID="1000"

ENV DEBIAN_FRONTEND=noninteractive

# The package mirror to build through. It answers on one network only, so
# resolving the name is the test for reaching it.
ARG APT_MIRROR="http://debian.lan.h3nc4.com"

# Substituted for Debian, not added beside it: apt fetches from every URI listed
# rather than trying them in order. Off this network the name does not resolve.
RUN host="${APT_MIRROR#http://}"; \
  if [ -n "${host}" ] && getent hosts "${host}" >/dev/null 2>&1; then \
    sed -i "s|^URIs: http://deb.debian.org/|URIs: ${APT_MIRROR}/|" \
      /etc/apt/sources.list.d/debian.sources; \
  fi && apt-get update -qq

# The base image lags behind Debian security fixes. Upgrade its own packages
# before installing more.
RUN apt-get upgrade -y -qq

# en_US is generated as the default, not as the only one. The definitions stay, so a
# developer who needs another locale runs locale-gen and gets it.
RUN apt-get install --no-install-recommends -y -qq locales && \
  echo "en_US.UTF-8 UTF-8" >/etc/locale.gen && \
  locale-gen en_US.UTF-8 && \
  update-locale LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8

RUN apt-get install --no-install-recommends -y -qq \
  bash-completion \
  ca-certificates \
  curl \
  file \
  git \
  gnupg \
  gosu \
  iputils-ping \
  iproute2 \
  jq \
  less \
  man-db \
  nano \
  net-tools \
  opendoas \
  openssh-client \
  procps \
  shellcheck \
  tini \
  tree \
  wget \
  yq

# Docker outside of Docker, which scripts/sonar.sh and every image build need.
RUN apt-get install --no-install-recommends -y -qq \
  docker-cli \
  docker-buildx

RUN apt-get install --no-install-recommends -y -qq \
  brotli \
  gzip \
  xz-utils

################################################################################
# The developing user and doas. GID 110 matches the docker group the socket
# usually carries, and entrypoint.sh corrects it at run time when it differs.
RUN addgroup --gid "${GID}" "${USER}"
RUN adduser --uid "${UID}" --gid "${GID}" \
  --shell "/bin/bash" --disabled-password "${USER}"
RUN addgroup --gid 110 docker && usermod -aG docker "${USER}"
RUN printf "permit nopass nolog keepenv %s as root\n" "${USER}" >/etc/doas.conf && \
  chmod 400 /etc/doas.conf && \
  printf "%s\nset -e\n%s\n" "#!/bin/sh" "doas \$@" >/usr/local/bin/sudo && \
  chmod a+rx /usr/local/bin/sudo

################################################################################
# The scripts every repository was carrying its own copy of.
COPY scripts/switch-user.sh /usr/local/bin/switch-user.sh
COPY scripts/entrypoint.sh /usr/local/bin/entrypoint.sh
COPY scripts/sonar.sh /usr/local/bin/sonar
RUN chmod +x /usr/local/bin/switch-user.sh /usr/local/bin/entrypoint.sh \
  /usr/local/bin/sonar

# The apt lists and the caches, which any later install fetches again. Documentation,
# locales and their definitions stay: this is a full Debian to develop in.
RUN apt-get clean && rm -rf /var/lib/apt/lists/* && \
  if [ -n "${APT_MIRROR}" ]; then \
    sed -i "s|^URIs: ${APT_MIRROR}/|URIs: http://deb.debian.org/|" \
      /etc/apt/sources.list.d/debian.sources; \
  fi
RUN rm -rf /var/cache/* /var/log/* /tmp/*

################################################################################
# Squashed, so a repository building on this inherits one layer rather than ten.
FROM scratch AS final

ARG USER="dev"
ENV USER="${USER}" \
  LANG="en_US.UTF-8" \
  LC_ALL="en_US.UTF-8"

COPY --from=base / /

USER "${USER}"
ENTRYPOINT ["/usr/bin/tini", "--", "/usr/local/bin/entrypoint.sh"]
CMD ["/usr/bin/sleep", "infinity"]
