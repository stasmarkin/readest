#!/usr/bin/env bash
# Tests for the invariant check of selfhost/server/remote.sh (step1_checks) and --accept-invariants,
# with a fake docker that serves fixture compose configs. Run: bash selfhost/test/remote-invariants.test.sh
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REMOTE="$HERE/../server/remote.sh"
DEPLOY="$HERE/../server/deploy.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/bin" "$TMP/cur" "$TMP/new/volumes/db/migrations"
printf 'POSTGRES_PASSWORD=secret-password\n' >"$TMP/cur/.env"

# Fake docker: `compose --project-directory <d> ... config [--format json]` prints <d>/config.json;
# `exec` (journal and file_size queries) prints nothing.
cat >"$TMP/bin/docker" <<'SH'
#!/usr/bin/env bash
if [[ "$1" == compose ]]; then
  while [[ $# -gt 0 ]]; do [[ "$1" == --project-directory ]] && d="$2"; shift; done
  cat "$d/config.json"
fi
SH
chmod +x "$TMP/bin/docker"

# Prod-like config; the new one is this config with one Python statement applied to dict c.
cat >"$TMP/base.json" <<'JSON'
{"name": "readest", "networks": {"coolify": {}, "default": {}}, "volumes": {"db-data": {"name": "readest_db-data"}},
 "services": {
  "client": {"image": "ghcr.io/readest/readest:sha-old", "networks": {"coolify": {}, "default": {}},
             "labels": {"traefik.http.routers.readest-web.rule": "PathPrefix(`/api/`) && !PathPrefix(`/api/stripe/`)"}},
  "db": {"container_name": "supabase-db", "image": "supabase/postgres:15.8", "networks": {"default": {}},
         "volumes": [{"type": "volume", "source": "db-data", "target": "/var/lib/postgresql/data"}]}}}
JSON
cp "$TMP/base.json" "$TMP/cur/config.json"
variant() {
  python3 -c 'import json, sys; c = json.load(open(sys.argv[1])); exec(sys.argv[2]); json.dump(c, open(sys.argv[3], "w"))' \
    "$TMP/base.json" "$1" "$TMP/new/config.json"
}

pass=0
fail=0
# step1_checks with staging, the migration journal and the space check stubbed out.
check() {
  local name="$1" want="$2" accept="$3" change="$4" expect="$5" got=ok
  variant "$change"
  PATH="$TMP/bin:$PATH" READEST_REMOTE_LIB=1 READEST_REMOTE_DIR="$TMP/cur" bash -c '
    accept="$2" new="$3"
    source "$1"
    accept_invariants="$accept"
    stage_new_tree() { new_tree="$new"; }
    applied_migrations() { :; }
    check_space() { log "reached check_space"; }
    step1_checks sha-new' _ "$REMOTE" "$accept" "$TMP/new" >"$TMP/out" 2>&1 || got=fail
  if [[ $got == "$want" ]] && grep -qF -- "$expect" "$TMP/out"; then
    pass=$((pass + 1))
    echo "PASS $name"
  else
    fail=$((fail + 1))
    echo "FAIL $name (got $got, want $want with '$expect'): $(tail -3 "$TMP/out")"
  fi
}

# shellcheck disable=SC2016 # backticks are Traefik syntax, not a command substitution
gift='c["services"]["client"]["labels"]["traefik.http.routers.readest-web.rule"] += " && !PathPrefix(`/api/gift/`)"'
check "no changes" ok 0 'c["services"]["client"]["image"] = "ghcr.io/readest/readest:sha-new"' "invariants: no changes"
check "Traefik label changed: stops" fail 0 "$gift" "repeat with --accept-invariants"
check "Traefik label changed: diff printed" fail 0 "$gift" "/api/gift/"
check "Traefik label changed, accepted: goes on" ok 1 "$gift" "reached check_space"
check "Traefik label changed, accepted: logged" ok 1 "$gift" "accepted by --accept-invariants"
check "db image changed, accepted: goes on" ok 1 'c["services"]["db"]["image"] = "supabase/postgres:15.9"' "reached check_space"
check "container name changed, accepted: stops" fail 1 'c["services"]["db"]["container_name"] = "db"' "does not cover that"
check "volume renamed, accepted: stops" fail 1 'c["volumes"]["db-data"]["name"] = "other_db-data"' "does not cover that"
check "port published, accepted: stops" fail 1 'c["services"]["db"]["ports"] = [{"published": "5432", "target": 5432}]' "does not cover that"
check "label and network changed, accepted: stops" fail 1 "$gift; c['services']['db']['networks']['coolify'] = {}" "does not cover that"
check "printed diff masks .env values" fail 0 'c["services"]["client"]["labels"]["traefik.x"] = "secret-password"' "invariants changed"
if grep -q 'secret-password' "$TMP/out"; then fail=$((fail + 1)); echo "FAIL   secret leaked: $(cat "$TMP/out")"; else pass=$((pass + 1)); echo "PASS   secret masked"; fi

# deploy.sh refuses the flag for a rollback before touching git, docker or the target.
if out="$(bash "$DEPLOY" --rollback 20260101-000000 --accept-loss --accept-invariants 2>&1)"; then
  fail=$((fail + 1)); echo "FAIL rollback with --accept-invariants: accepted"
elif grep -q 'only for --dry-run and --deploy' <<<"$out"; then
  pass=$((pass + 1)); echo "PASS rollback with --accept-invariants: refused"
else
  fail=$((fail + 1)); echo "FAIL rollback with --accept-invariants: $out"
fi

echo "passed=$pass failed=$fail"
[[ $fail -eq 0 ]]
