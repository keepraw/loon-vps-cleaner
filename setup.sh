#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
umask 077

INSTALL_DIR="$(pwd)"
ENV_FILE="$INSTALL_DIR/.env"
SITE_FILE="/etc/caddy/sites/loon-vps-cleaner.caddy"

say() { printf '\n==> %s\n' "$*"; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
package_installed() {
  command -v dpkg-query >/dev/null 2>&1 && \
    dpkg-query -W -f='${Status}' "$1" 2>/dev/null | grep -q 'install ok installed'
}

[ "$(id -u)" -eq 0 ] || die 'Run as root: sudo bash setup.sh'
systemctl is-active --quiet caddy.service || die 'caddy.service is not active. Run host/bootstrap.sh from keepraw/ops first.'

read_site_env() {
  local key value
  domain=''
  admin_name=''
  admin_hash=''
  while IFS='=' read -r key value || [[ -n "$key" ]]; do
    case "$key" in
      DOMAIN|ADMIN_USER|ADMIN_HASH)
        value="${value#"${value%%[![:space:]]*}"}"
        value="${value%"${value##*[![:space:]]}"}"
        case "$value" in
          \'*\'|\"*\") value="${value:1:${#value}-2}" ;;
        esac
        case "$key" in
          DOMAIN) domain="$value" ;;
          ADMIN_USER) admin_name="$value" ;;
          ADMIN_HASH) admin_hash="$value" ;;
        esac
        ;;
    esac
  done < "$ENV_FILE"
  [[ -n "$domain" && -n "$admin_name" && -n "$admin_hash" ]] ||
    die 'DOMAIN, ADMIN_USER and ADMIN_HASH must all be set in .env. Fill in the missing values, then rerun setup.sh.'
}

if [ -e "$ENV_FILE" ]; then
  read_site_env
fi

[ -r /etc/os-release ] || die 'Cannot identify Linux distribution: /etc/os-release is missing.'
# shellcheck disable=SC1091
. /etc/os-release
DISTRO_ID="${ID:-unknown}"
DISTRO_VERSION="${VERSION_ID:-unknown}"
DISTRO_CODENAME="${VERSION_CODENAME:-${UBUNTU_CODENAME:-}}"

install_docker_engine() {
  case "$DISTRO_ID" in
    debian|ubuntu) ;;
    *) die "Docker is missing. Automatic installation supports Debian/Ubuntu only; install Docker Engine + Compose V2 for $DISTRO_ID manually, then rerun setup.sh. Existing Docker installations are never replaced." ;;
  esac
  command -v apt-get >/dev/null 2>&1 || die 'apt-get is unavailable; install Docker Engine + Compose V2 manually.'
  [ -n "$DISTRO_CODENAME" ] || die "Cannot determine $DISTRO_ID release codename; refusing to guess a Docker APT suite."
  for pkg in docker.io docker-ce docker-ce-cli podman podman-docker moby-engine moby-cli containerd containerd.io runc docker-doc docker-compose; do
    if package_installed "$pkg"; then
      die "Package $pkg is already installed but the Docker CLI is missing. I will not replace or remove an existing container runtime. Repair that installation manually, then rerun."
    fi
  done
  say "Installing Docker Engine from Docker's official $DISTRO_ID repository ($DISTRO_CODENAME)"
  apt-get update
  apt-get install -y ca-certificates curl python3
  install -m 0755 -d /etc/apt/keyrings
  if [ ! -s /etc/apt/keyrings/docker-loon-vps-cleaner.asc ]; then
    curl -fsSL https://download.docker.com/linux/"$DISTRO_ID"/gpg \
      -o /etc/apt/keyrings/docker-loon-vps-cleaner.asc.tmp
    install -m 0644 /etc/apt/keyrings/docker-loon-vps-cleaner.asc.tmp \
      /etc/apt/keyrings/docker-loon-vps-cleaner.asc
    rm -f /etc/apt/keyrings/docker-loon-vps-cleaner.asc.tmp
  fi
  arch="$(dpkg --print-architecture)"
  source_file="/etc/apt/sources.list.d/docker-loon-vps-cleaner.sources"
  if [ ! -f "$source_file" ]; then
    cat > "$source_file" <<DOCKER_SOURCES
Types: deb
URIs: https://download.docker.com/linux/$DISTRO_ID
Suites: $DISTRO_CODENAME
Components: stable
Architectures: $arch
Signed-By: /etc/apt/keyrings/docker-loon-vps-cleaner.asc
DOCKER_SOURCES
  fi
  apt-get update
  apt-cache policy docker-ce | grep -q 'Candidate: (none)' && \
    die "Docker does not publish a package for $DISTRO_ID/$DISTRO_CODENAME/$arch through the configured repository. Install a supported Docker Engine manually."
  apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
  systemctl enable --now docker
}

if ! command -v docker >/dev/null 2>&1; then
  say "Docker CLI is not installed ($DISTRO_ID $DISTRO_VERSION)."
  printf 'The installer can add Docker official APT packages on Debian/Ubuntu. It will not remove existing container runtimes.\n'
  read -r -p 'Install Docker Engine + Compose V2 now? [y/N] ' consent
  [[ "${consent:-}" =~ ^[Yy]$ ]] || die 'Install Docker manually, then rerun setup.sh.'
  install_docker_engine
fi

if ! docker compose version >/dev/null 2>&1; then
  say 'Docker Compose V2 plugin is missing.'
  if command -v apt-get >/dev/null 2>&1; then
    compose_pkg=''
    if apt-cache show docker-compose-plugin >/dev/null 2>&1; then
      compose_pkg='docker-compose-plugin'
    elif apt-cache show docker-compose-v2 >/dev/null 2>&1; then
      compose_pkg='docker-compose-v2'
    fi
    if [ -n "$compose_pkg" ]; then
      read -r -p "Install only the $compose_pkg package (without replacing Docker Engine)? [y/N] " consent
      if [[ "${consent:-}" =~ ^[Yy]$ ]]; then
        apt-get install -y "$compose_pkg"
      fi
    fi
  fi
fi
docker compose version >/dev/null 2>&1 || die 'Docker Compose V2 is required. Install the Compose plugin matching your existing Docker Engine, then rerun setup.sh.'
if ! docker info >/dev/null 2>&1; then
  if command -v systemctl >/dev/null 2>&1 && systemctl list-unit-files docker.service >/dev/null 2>&1; then
    read -r -p 'Docker daemon is not responding. Try starting the existing docker.service? [y/N] ' consent
    if [[ "${consent:-}" =~ ^[Yy]$ ]]; then
      systemctl start docker
    fi
  fi
fi
docker info >/dev/null 2>&1 || die 'Docker daemon is unavailable. Check your existing Docker service/context; no containers or packages were changed.'
if ! command -v python3 >/dev/null 2>&1; then
  if command -v apt-get >/dev/null 2>&1; then
    apt-get update && apt-get install -y python3
  else
    die 'Python 3 is required for generating secrets. Install python3 and rerun.'
  fi
fi

if [ ! -e "$ENV_FILE" ]; then
  read -r -p 'Domain (e.g. cleaner.example.com): ' domain
  [[ "$domain" =~ ^[A-Za-z0-9][A-Za-z0-9.-]*\.[A-Za-z]{2,}$ ]] || die 'Invalid domain.'
  read -r -p 'Admin username [admin]: ' admin_name
  admin_name="${admin_name:-admin}"
  [[ "$admin_name" =~ ^[a-zA-Z0-9_-]{3,40}$ ]] || die 'Admin username must use 3-40 letters, digits, underscores or hyphens.'
  read -r -s -p 'Admin password (at least 10 characters): ' admin_password
  printf '\n'
  [ "${#admin_password}" -ge 10 ] || die 'Password too short; use at least 10 characters.'
  read -r -s -p 'Confirm admin password: ' admin_confirm
  printf '\n'
  [ "$admin_password" = "$admin_confirm" ] || die 'Passwords differ.'

  admin_hash="$(printf '%s\n' "$admin_password" | caddy hash-password --algorithm bcrypt)"
  [ -n "$admin_hash" ] || die 'Could not generate Caddy bcrypt password hash.'
  unset admin_password admin_confirm

  secret_path="/$(python3 -c 'import secrets;print(secrets.token_urlsafe(32))')"
  fernet="$(python3 -c 'import os,base64;print(base64.urlsafe_b64encode(os.urandom(32)).decode())')"
  fingerprint="$(python3 -c 'import secrets;print(secrets.token_hex(32))')"
  hk="$(python3 -c 'import secrets;print(secrets.token_urlsafe(36))')"
  us="$(python3 -c 'import secrets;print(secrets.token_urlsafe(36))')"
  jp="$(python3 -c 'import secrets;print(secrets.token_urlsafe(36))')"
  over="$(python3 -c 'import secrets;print(secrets.token_urlsafe(36))')"

  cat > "$ENV_FILE" <<ENV
DOMAIN=$domain
PUBLIC_BASE_URL=https://$domain
ADMIN_USER=$admin_name
ADMIN_HASH='$admin_hash'
SUBSTORE_SECRET_PATH=$secret_path
SNAPSHOT_KEY=$fernet
FINGERPRINT_KEY=$fingerprint
FEED_TOKEN_HK=$hk
FEED_TOKEN_US=$us
FEED_TOKEN_JP=$jp
FEED_TOKEN_OVERSEAS=$over
TZ=Asia/Shanghai
ENV
  chmod 600 "$ENV_FILE"
fi

mkdir -p data/registry data/sub-store backups
chmod 700 data/registry data/sub-store backups
chown 10001:10001 data/registry

wait_for_registry() {
  local attempt
  for ((attempt = 0; attempt < 30; attempt++)); do
    if curl --fail --silent --max-time 2 --output /dev/null http://127.0.0.1:8110/api/status; then
      return 0
    fi
    sleep 1
  done
  return 1
}

render_caddy_site() {
  cat <<CADDY
$domain {
  encode zstd gzip

  @feed path /loon/*
  handle @feed {
    header Cache-Control "private, no-store"
    reverse_proxy 127.0.0.1:8110
  }

  @admin path /manager /manager/* /api/* /static/*
  handle @admin {
    basic_auth {
      $admin_name $admin_hash
    }
    header X-Content-Type-Options "nosniff"
    header Referrer-Policy "no-referrer"
    header X-Frame-Options "DENY"
    reverse_proxy 127.0.0.1:8110
  }

  handle {
    respond "Not found" 404
  }
}
CADDY
}

docker compose up -d --build
wait_for_registry || die 'Registry did not become ready at http://127.0.0.1:8110/api/status.'

site_stage="$(mktemp -d "${SITE_FILE%/*}/.loon-vps-cleaner.XXXXXX")"
trap 'rm -rf -- "$site_stage"' EXIT
if [ -e "$SITE_FILE" ] || [ -L "$SITE_FILE" ]; then
  cp -a -- "$SITE_FILE" "$site_stage/previous"
fi
render_caddy_site > "$site_stage/current"
chgrp caddy "$site_stage/current"
chmod 640 "$site_stage/current"
mv -Tf -- "$site_stage/current" "$SITE_FILE"

if ! caddy validate --config /etc/caddy/Caddyfile >/dev/null 2>&1; then
  if [ -e "$site_stage/previous" ] || [ -L "$site_stage/previous" ]; then
    mv -Tf -- "$site_stage/previous" "$SITE_FILE"
  else
    rm -f -- "$SITE_FILE"
  fi
  die 'Caddy validation failed. The previous site configuration has been restored.'
fi
systemctl reload caddy
say "Loon VPS Cleaner is ready: https://$domain/manager/"
