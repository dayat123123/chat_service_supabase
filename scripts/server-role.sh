#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$(readlink -f "$0")")/.."
ENV_FILE=docker/.env
TOOLS_IMG=olt-social/tools:0.1.0

ok() { printf '\033[32m  ok  %s\033[0m\n' "$*"; }
warn() { printf '\033[33m  !   %s\033[0m\n' "$*"; }
die() { printf '\033[31m  x   %s\033[0m\n' "$*" >&2; exit 1; }

[ -f "$ENV_FILE" ] || die "docker/.env is missing. Run: make gen-secrets"

env_get() { sed -n "s/^$1=//p" "$ENV_FILE" | tail -1 | tr -d '"\r'; }
env_set() {
  local tmp
  tmp=$(mktemp)
  awk -v k="$1" -v v="$2" '
    $0 ~ "^"k"=" { if (!done) print k"="v; done = 1; next }
    { print }
    END { if (!done) print k"="v }
  ' "$ENV_FILE" > "$tmp"
  cat "$tmp" > "$ENV_FILE"
  rm -f "$tmp"
}
env_unset() {
  local tmp
  tmp=$(mktemp)
  grep -v "^$1=" "$ENV_FILE" > "$tmp" || true
  cat "$tmp" > "$ENV_FILE"
  rm -f "$tmp"
}
private_ipv4() {
  [[ $1 =~ ^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})$ ]] || return 1
  local a=${BASH_REMATCH[1]} b=${BASH_REMATCH[2]} c=${BASH_REMATCH[3]} d=${BASH_REMATCH[4]}
  [ "$a" -le 255 ] && [ "$b" -le 255 ] && [ "$c" -le 255 ] && [ "$d" -le 255 ] || return 1
  [ "$a" -eq 10 ] || { [ "$a" -eq 172 ] && [ "$b" -ge 16 ] && [ "$b" -le 31 ]; } || { [ "$a" -eq 192 ] && [ "$b" -eq 168 ]; }
}
lan_ip() {
  local ip
  ip=$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for (i = 1; i < NF; i++) if ($i == "src") {print $(i + 1); exit}}')
  private_ipv4 "${ip:-}" && echo "$ip"
}
mem_mb() { awk '/MemTotal/ {printf "%d", $2 / 1024}' /proc/meminfo; }

current=$(env_get SERVER_ROLE)
current=${current:-all}
case "$current" in all) default=1 ;; db) default=2 ;; app) default=3 ;; *) default=1 ;; esac

choice=${SERVER_ROLE_CHOICE:-}
if [ -z "$choice" ]; then
  echo
  echo "  What does this server run?"
  echo "    1) Everything: application and database (choose this when you have one server)"
  echo "    2) Database only"
  echo "    3) Application only, the database is on another server"
  read -r -p "  Choose [$default]: " choice
  choice=${choice:-$default}
fi

unset_db_sizing() {
  for key in DB_LISTEN_ADDR DB_PUBLISH_PORT DB_CPUS DB_MEMORY DB_SHARED_BUFFERS DB_EFFECTIVE_CACHE_SIZE; do
    env_unset "$key"
  done
}

case "$choice" in
  1)
    mem=$(mem_mb)
    db_mem=$(( mem * 35 / 100 ))
    [ "$db_mem" -ge 2048 ] || db_mem=2048
    db_cpus=$(( $(nproc) / 2 ))
    [ "$db_cpus" -ge 2 ] || db_cpus=2
    unset_db_sizing
    env_set SERVER_ROLE all
    env_unset DB_SERVER
    env_set DB_CPUS "$db_cpus"
    env_set DB_MEMORY "${db_mem}M"
    env_set DB_SHARED_BUFFERS "$(( db_mem / 4 ))MB"
    env_set DB_EFFECTIVE_CACHE_SIZE "$(( db_mem * 3 / 4 ))MB"
    ok "this server runs everything (application and database)"
    ok "database gets ${db_cpus} of $(nproc) CPU and ${db_mem} MB of ${mem} MB RAM"
    ;;
  2)
    ip=$(lan_ip) || die "No office LAN IP (10.x, 172.16-31.x, 192.168.x) found on this server. The database server must be on the office LAN, not on a public IP."
    mem=$(mem_mb)
    db_mem=$(( mem * 3 / 4 ))
    env_set SERVER_ROLE db
    env_unset DB_SERVER
    env_set DB_LISTEN_ADDR "$ip"
    env_set DB_PUBLISH_PORT 5432
    env_set DB_CPUS "$(nproc)"
    env_set DB_MEMORY "${db_mem}M"
    env_set DB_SHARED_BUFFERS "$(( db_mem / 4 ))MB"
    env_set DB_EFFECTIVE_CACHE_SIZE "$(( db_mem * 3 / 4 ))MB"
    ok "this server runs only the database, reachable at $ip:5432 from the office LAN"
    ok "database memory: ${db_mem} MB of ${mem} MB RAM, $(nproc) CPU"
    echo "  On the application server run: make server-role, choose 3, and enter $ip"
    ;;
  3)
    previous=$(env_get DB_SERVER)
    read -r -p "  IP of the database server (for example 192.168.0.240)${previous:+ [$previous]}: " ip
    ip=${ip:-$previous}
    private_ipv4 "$ip" || die "Enter the office LAN IP of the database server (10.x, 172.16-31.x, or 192.168.x): $ip"
    if ! timeout 5 bash -c "exec 3<>/dev/tcp/$ip/5432" 2>/dev/null; then
      die "Cannot reach $ip:5432. Check that the database server is installed and running (make up there), that the IP is right, and that no firewall blocks port 5432."
    fi
    ok "port 5432 on $ip is reachable"
    if docker image inspect "$TOOLS_IMG" > /dev/null 2>&1 && [ -s docker/secrets/postgres_password ]; then
      if docker run --rm --network host -e PGCONNECT_TIMEOUT=5 \
          -v "$PWD/docker/secrets/postgres_password:/run/secrets/postgres_password:ro" --entrypoint sh "$TOOLS_IMG" \
          -c "PGPASSWORD=\$(cat /run/secrets/postgres_password) psql -X -q -h $ip -U postgres -d postgres -tAc 'select 1'" \
          > /dev/null 2>&1; then
        ok "logged in to the database on $ip with this server's password"
      else
        die "Reached $ip:5432 but the login failed. Copy docker/secrets/ from this server to the database server before moving the data (docs/panduan/skalabilitas.md)."
      fi
    else
      warn "login not checked (tools image or password file missing); make up will report it"
    fi
    unset_db_sizing
    env_set SERVER_ROLE app
    env_set DB_SERVER "$ip"
    ok "this server runs the application; the database is on $ip"
    ;;
  *)
    die "Choose 1, 2, or 3"
    ;;
esac
[ -n "${SERVER_ROLE_CHOICE:-}" ] || echo "  Next: make up"
