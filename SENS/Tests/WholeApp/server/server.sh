#!/usr/bin/env bash
# A private Matrix server on this computer for the tests of the whole app, with nobody on it:
#   server.sh start <folder>   starts it, with all its data in the folder
#   server.sh stop <folder>    stops it
#   server.sh prepare          only downloads and builds what the start needs
# Synapse answers at https://localhost:8448 and MAS at https://localhost:8449, both with a certificate that
# <folder>/ca.pem signs. Only this computer can reach them.
#
# It uses Docker if that is running. Otherwise it installs everything into its own cache folder, for which it needs
# Rust and Python 3.11 or newer. MAS isn't published for the Mac, so the first time takes about 10 minutes.
set -euo pipefail

# The versions that SENS runs. Change them here when the live ones change.
export SYNAPSE_VERSION=1.167.1
export MAS_VERSION=1.31.1
export POSTGRES_VERSION=17.12

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CACHE="${SENS_TEST_CACHE:-$HOME/Library/Caches/sens-whole-app}/synapse-${SYNAPSE_VERSION}-mas-${MAS_VERSION}-postgres-${POSTGRES_VERSION}"
MAS_DOWNLOADS="https://github.com/element-hq/matrix-authentication-service/releases/download/v${MAS_VERSION}"
POSTGRES_DOWNLOADS=https://repo1.maven.org/maven2/io/zonky/test/postgres

uses_docker() { [ "${SENS_TEST_DOCKER:-yes}" = yes ] && docker info >/dev/null 2>&1; }
in_docker() { DATA="$DATA" docker compose --progress quiet --file "$HERE/docker-compose.yml" "$@"; }

# --- Without Docker ---

prepare() {
  mkdir -p "$CACHE"
  case "$(uname -sm)" in
    "Darwin arm64") local postgres=darwin-arm64v8 mas=aarch64-linux ;;
    "Linux x86_64") local postgres=linux-amd64 mas=x86_64-linux ;;
    *) echo "Without Docker, this only runs on a Mac with an Apple chip." >&2; exit 1 ;;
  esac

  if [ ! -x "$CACHE/postgres/bin/postgres" ]; then
    echo "Downloading PostgreSQL ${POSTGRES_VERSION}"
    rm -rf "$CACHE/postgres" && mkdir "$CACHE/postgres"
    download "$POSTGRES_DOWNLOADS/embedded-postgres-binaries-$postgres/${POSTGRES_VERSION}.0/embedded-postgres-binaries-$postgres-${POSTGRES_VERSION}.0.jar" "$CACHE/postgres.jar"
    unzip -qo "$CACHE/postgres.jar" '*.txz' -d "$CACHE/postgres"
    tar xf "$CACHE"/postgres/*.txz -C "$CACHE/postgres"
  fi

  if [ ! -x "$CACHE/synapse/bin/python" ] || ! "$CACHE/synapse/bin/python" -c "import synapse" 2>/dev/null; then
    echo "Installing Synapse ${SYNAPSE_VERSION}"
    "$(python)" -m venv --clear "$CACHE/synapse"
    "$CACHE/synapse/bin/pip" install --quiet --disable-pip-version-check "matrix-synapse==${SYNAPSE_VERSION}"
  fi

  if [ ! -x "$CACHE/mas/mas-cli" ]; then
    echo "Downloading MAS ${MAS_VERSION}"
    rm -rf "$CACHE/mas" && mkdir "$CACHE/mas"
    download "$MAS_DOWNLOADS/mas-cli-$mas.tar.gz" "$CACHE/mas.tar.gz"
    if [ "$(uname)" = Linux ]; then
      tar xf "$CACHE/mas.tar.gz" -C "$CACHE/mas"
    else
      # The pages and rules are the same on every system. Only the program itself has to be built.
      tar xf "$CACHE/mas.tar.gz" -C "$CACHE/mas" ./share
      echo "Building MAS for the Mac, this takes about 10 minutes"
      CARGO_PROFILE_RELEASE_LTO=off CARGO_PROFILE_RELEASE_OPT_LEVEL=1 \
        cargo install --quiet --locked --git https://github.com/element-hq/matrix-authentication-service --tag "v${MAS_VERSION}" \
        --no-default-features --features dist --root "$CACHE/mas-build" mas-cli
      mv "$CACHE/mas-build/bin/mas-cli" "$CACHE/mas/mas-cli"
      rm -rf "$CACHE/mas-build"
    fi
  fi
}

download() {
  curl --fail --silent --show-error --location --retry 5 --retry-all-errors --output "$2" "$1"
  (cd "$(dirname "$2")" && grep "  $(basename "$1")$" "$HERE/checksums.txt" | sed "s|  .*|  $(basename "$2")|" | shasum -a 256 --check --quiet)
}

python() {
  local candidate
  for candidate in python3 python3.15 python3.14 python3.13 python3.12 python3.11; do
    if "$candidate" -c 'import sys; sys.exit(sys.version_info < (3, 11))' 2>/dev/null; then
      command -v "$candidate"
      return
    fi
  done
  echo "Synapse needs Python 3.11 or newer." >&2
  exit 1
}

start_without_docker() {
  prepare
  "$CACHE/postgres/bin/initdb" --pgdata "$DATA/postgres" --username postgres --auth trust --no-sync >/dev/null
  run_in_background postgres "$CACHE/postgres/bin/postgres" -D "$DATA/postgres" -p 8447 -c listen_addresses=localhost -c unix_socket_directories= -c fsync=off
  until (exec 3<>/dev/tcp/localhost/8447) 2>/dev/null; do sleep 0.2; done
  run_in_background synapse "$CACHE/synapse/bin/python" -m synapse.app.homeserver -c "$DATA/synapse.yaml"
  cd "$CACHE/mas" # MAS looks for its pages beside itself.
  run_in_background mas ./mas-cli -c "$DATA/mas.yaml" -c "$DATA/mas-secrets.yaml" server
}

run_in_background() {
  local name="$1"
  shift
  "$@" >"$DATA/$name.log" 2>&1 &
  echo $! >"$DATA/$name.pid"
}

mas_cli() {
  if uses_docker; then
    docker run --rm "ghcr.io/element-hq/matrix-authentication-service:${MAS_VERSION}" "$@"
  else
    (cd "$CACHE/mas" && ./mas-cli "$@")
  fi
}

# --- The server ---

start() {
  local port
  for port in 8445 8446 8447 8448 8449; do
    if (exec 3<>"/dev/tcp/127.0.0.1/$port") 2>/dev/null; then
      echo "Something already uses port $port, perhaps a test server that wasn't stopped." >&2
      exit 1
    fi
  done

  mkdir -p "$DATA"
  local bind=127.0.0.1
  if uses_docker; then bind=0.0.0.0; else prepare; fi # In Docker, docker-compose.yml keeps others out.
  local file
  for file in synapse.yaml mas.yaml; do
    sed -e "s|@DATA@|$DATA|" -e "s|@BIND@|$bind|" "$HERE/$file" >"$DATA/$file"
  done
  mas_cli config generate 2>/dev/null | awk '/^[a-z]/ { keep = /^secrets:/ } keep' >"$DATA/mas-secrets.yaml"
  echo '{version: 1, disable_existing_loggers: false, handlers: {console: {class: logging.StreamHandler}}, root: {level: INFO, handlers: [console]}}' >"$DATA/synapse-log.yaml"
  echo "ed25519 test $(openssl rand -base64 32 | tr -d '=\n')" >"$DATA/signing.key"
  make_certificate

  if uses_docker; then in_docker up --detach --quiet-pull; else start_without_docker; fi

  local url
  for url in https://localhost:8448/health https://localhost:8449/.well-known/openid-configuration; do
    if ! curl --silent --show-error --fail --cacert "$DATA/ca.pem" --retry 60 --retry-delay 1 --retry-all-errors --output /dev/null "$url" 2>"$DATA/curl.log"; then
      echo "The test server doesn't answer at $url. Its logs are in $DATA." >&2
      stop
      exit 1
    fi
  done
}

# Nobody keeps the key of the authority, so the certificate that the simulator is told to trust can't sign anything else.
make_certificate() {
  (
    cd "$DATA"
    openssl req -x509 -newkey rsa:2048 -nodes -days 30 -subj "/CN=Test of the SENS app" -keyout ca.key -out ca.pem
    openssl req -newkey rsa:2048 -nodes -subj "/CN=localhost" -keyout certificate.key -out request.pem
    printf 'subjectAltName=DNS:localhost\nextendedKeyUsage=serverAuth\nbasicConstraints=CA:FALSE\n' >extensions
    openssl x509 -req -in request.pem -CA ca.pem -CAkey ca.key -CAcreateserial -days 30 -sha256 -extfile extensions -out certificate.pem
    rm ca.key request.pem extensions
  ) 2>/dev/null
}

stop() {
  if uses_docker; then
    in_docker logs --no-color >"$DATA/docker.log" 2>&1 || true
    in_docker down --volumes --timeout 1 2>/dev/null
    return
  fi
  local name
  for name in mas synapse postgres; do
    [ -f "$DATA/$name.pid" ] && kill "$(cat "$DATA/$name.pid")" 2>/dev/null || true
  done
}

command="${1:-}"
case "$command" in
  start | stop)
    DATA="${2:?which folder?}"
    "$command"
    ;;
  prepare) uses_docker || prepare ;;
  *) echo "server.sh start|stop <folder>, server.sh prepare" >&2; exit 1 ;;
esac
