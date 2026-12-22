#!/usr/bin/env bash
set -euo pipefail
export HOME=/tmp/workshop PGHOST=/tmp/workshop PGPORT=5432 PGDATABASE=postgres
export PGDATA="$HOME/data16" PAGER=cat PGOPTIONS='-c jit=off'
export PATH="$HOME/current/usr/lib/postgresql/16/bin:$PATH"
mkdir -m 700 "$HOME"
cd "$HOME"
mode=${1:-learn}
exec 3<&0
count=0
trap 'echo "Stopped at exercise $count. Inspect the error above before retrying." >&2' ERR

exercise() {
  local title=$1 goal=$2 commands answer
  commands=$(cat)
  count=$((count+1))
  printf '\n── %02d  %s ──\n%s\n\n%s\n\n' "$count" "$title" "$goal" "$commands"
  if [[ $mode == learn ]]; then
    while true; do
      read -rp '[Enter] run   [s] Linux shell   [q] quit > ' answer <&3
      case "$answer" in
        s) bash --norc -i <&3 || true ;;
        q) exit 0 ;;
        '') break ;;
      esac
    done
  fi
  bash -euo pipefail -c "$commands"
  printf 'PASS  %02d  %s\n' "$count" "$title"
}

exercise 'Inspect the Linux host' 'Confirm the service account, free disk space and available installation media.' <<'STEP'
id
test "$(id -un)" = postgres
cat /etc/os-release
df -h .
du -sh /media/base /media/patch
STEP

exercise 'Install PostgreSQL 16.8' 'Install a staged binary distribution into a private prefix. Keep the original for rollback.' <<'STEP'
cp -R /media/base release16
ln -s release16 current
postgres --version | grep '16\.8'
STEP

exercise 'Initialize a cluster' 'Use peer authentication on a private Unix socket. Disable TCP entirely.' <<'STEP'
initdb --no-locale -E UTF8 --auth-local=peer --auth-host=reject
printf "listen_addresses = ''\nunix_socket_directories = '%s'\njit = off\n" "$HOME" >> "$PGDATA/postgresql.conf"
stat -c '%a %U %n' "$PGDATA"
test "$(stat -c %a "$PGDATA")" = 700
STEP

exercise 'Start and inspect the service' 'Read the startup log and verify readiness before creating a database.' <<'STEP'
pg_ctl -l "$HOME/server16.log" -w start
tail -5 server16.log
pg_isready
createdb orders
psql -XAtc 'show server_version_num' | grep -x 160008
STEP

export PGDATABASE=orders
exercise 'Load a disposable workload' 'Create 100,000 historical events and measure their storage footprint.' <<'STEP'
psql -X -v ON_ERROR_STOP=1 <<'SQL'
CREATE TABLE events(id integer PRIMARY KEY, payload text NOT NULL);
INSERT INTO events SELECT i, repeat(md5(i::text), 8) FROM generate_series(1,100000) i;
SELECT pg_size_pretty(pg_total_relation_size('events'));
SQL
STEP

exercise 'Provision a read-only login' 'Use a group role. Verify that the account can read but cannot delete records.' <<'STEP'
psql -X -v ON_ERROR_STOP=1 <<'SQL'
CREATE ROLE reporting NOLOGIN;
CREATE ROLE analyst LOGIN;
GRANT CONNECT ON DATABASE orders TO reporting;
GRANT USAGE ON SCHEMA public TO reporting;
GRANT SELECT ON events TO reporting;
GRANT reporting TO analyst;
SET ROLE analyst;
SELECT count(*) FROM events;
SQL
test "$(psql -XAtc "SELECT has_table_privilege('analyst','events','DELETE')")" = f
STEP

exercise 'Revoke access' 'Remove membership and check effective access before reusing the account.' <<'STEP'
psql -X -v ON_ERROR_STOP=1 -c 'REVOKE reporting FROM analyst'
test "$(psql -XAtc "SELECT has_table_privilege('analyst','events','SELECT')")" = f
STEP

exercise 'Reclaim storage' 'Compare reusable space after VACUUM with disk reclaimed by VACUUM FULL. The rewrite takes an exclusive lock and requires extra disk.' <<'STEP'
size() { psql -XAtc "SELECT pg_total_relation_size('events')"; }
before=$(size)
psql -X -v ON_ERROR_STOP=1 -c 'DELETE FROM events WHERE id % 10 <> 0' -c 'VACUUM ANALYZE events'
echo "Original bytes: $before. After ordinary vacuum: $(size)"
psql -X -v ON_ERROR_STOP=1 -c 'VACUUM FULL ANALYZE events'
after=$(size)
echo "After rewrite: $after bytes"
test "$after" -lt "$before"
test "$(psql -XAtc 'SELECT count(*) FROM events')" = 10000
STEP

exercise 'Back up and rehearse recovery' 'Restore into a separate database and compare ordered data fingerprints before maintenance.' <<'STEP'
echo "SELECT md5(string_agg(id::text || payload, ',' ORDER BY id)) FROM events;" > fingerprint.sql
psql -XAtf fingerprint.sql > expected
test "$(wc -c < expected)" = 33
pg_dump -Fc -f orders.dump orders
createdb recovery
pg_restore --exit-on-error -d recovery orders.dump
psql -XAtd recovery -f fingerprint.sql | diff expected -
dropdb recovery
STEP

exercise 'Recover the last clean backup' 'The newest dump is missing. Restore older copies in isolation and check their contents. Can a full row count hide a bad write?' <<'STEP'
# Stage an incident in a disposable copy. Leave orders and its backup alone.
mkdir recovery_drill
cp orders.dump recovery_drill/01.dump
createdb incident_copy
pg_restore --exit-on-error -d incident_copy recovery_drill/01.dump
psql -X -v ON_ERROR_STOP=1 -d incident_copy -c "UPDATE events SET payload='bad import' WHERE id=10"
pg_dump -Fc -d incident_copy -f recovery_drill/02.dump
psql -X -v ON_ERROR_STOP=1 -d incident_copy -c "INSERT INTO events VALUES (100001, 'late arrival')"
pg_dump -Fc -d incident_copy -f recovery_drill/03.dump
dropdb incident_copy
# Lose only the newest dump created by this drill.
rm recovery_drill/03.dump

# Each restore starts empty. Compare with the independent exercise 9 baseline.
selected=none
for point in 03 02 01; do
  archive="recovery_drill/$point.dump"
  if [ ! -f "$archive" ]; then
    echo "$point: missing"
    continue
  fi
  createdb rescue_orders
  pg_restore --exit-on-error -d rescue_orders "$archive"
  rows=$(psql -XAt -v ON_ERROR_STOP=1 -d rescue_orders -c 'SELECT count(*) FROM events')
  psql -XAt -v ON_ERROR_STOP=1 -d rescue_orders -f fingerprint.sql > "recovery_drill/$point.actual"
  if [ "$rows" = 10000 ] && cmp -s expected "recovery_drill/$point.actual"; then
    selected=$point
    echo "$point: $rows rows, fingerprint verified"
    break
  fi
  echo "$point: $rows rows, rejected after data checks"
  dropdb rescue_orders
done

# Fail if the incident was skipped, a bad snapshot passed or no clean copy exists.
test "$selected" = 01
test -s recovery_drill/02.actual
test ! -e recovery_drill/03.dump
psql -XAt -v ON_ERROR_STOP=1 -d orders -f fingerprint.sql | diff expected -
echo "Recovered 01 in rescue_orders. Event 100001 requires replay."
STEP

exercise 'Patch PostgreSQL 16' 'Stage updated binaries, stop the service, switch releases and verify both the running version and the restored data fingerprint.' <<'STEP'
cp -R /media/patch patched16
patched16/usr/lib/postgresql/16/bin/postgres --version
pg_ctl -m fast -w stop
ln -sfn patched16 current
pg_ctl -l "$HOME/server16.log" -w start
version=$(psql -XAtc 'SHOW server_version_num')
echo "Running version number: $version"
test "$version" -gt 160008 && test "$version" -lt 170000 || exit 1
psql -XAtf fingerprint.sql | diff expected -
STEP

export NEW=/usr/lib/postgresql/17/bin
export OLD="$HOME/patched16/usr/lib/postgresql/16/bin"
exercise 'Check upgrade compatibility' 'Initialize an empty PostgreSQL 17 cluster and run pg_upgrade in check mode during a planned outage.' <<'STEP'
"$NEW/initdb" -D "$HOME/data17" --no-locale -E UTF8 --auth-local=peer --auth-host=reject
printf "listen_addresses = ''\nunix_socket_directories = '%s'\njit = off\n" "$HOME" >> data17/postgresql.conf
pg_ctl -m fast -w stop
"$NEW/pg_upgrade" -b "$OLD" -B "$NEW" -d "$PGDATA" -D "$HOME/data17" --check
STEP

exercise 'Upgrade from 16 to 17' 'Use copy mode to preserve the old cluster. Do not run the generated deletion script.' <<'STEP'
"$NEW/pg_upgrade" -b "$OLD" -B "$NEW" -d "$PGDATA" -D "$HOME/data17"
test -f data16/PG_VERSION
STEP

export PATH="$NEW:$PATH" PGDATA="$HOME/data17"
exercise 'Validate the upgraded service' 'Refresh planner statistics, compare every row and verify that revoked privileges stayed revoked.' <<'STEP'
pg_ctl -l "$HOME/server17.log" -w start
vacuumdb --all --analyze-in-stages
psql -XAtc 'SHOW server_version' | grep '^17\.'
psql -XAtf fingerprint.sql | diff expected -
test "$(psql -XAtc "SELECT has_table_privilege('analyst','events','SELECT')")" = f
STEP

exercise 'Rehearse a fallback' 'No client writes have occurred since cutover. Stop 17, verify the original patched cluster, then return to 17.' <<'STEP'
pg_ctl -m fast -w stop
"$OLD/pg_ctl" -D "$HOME/data16" -l "$HOME/server16.log" -w start
psql -XAtc 'SHOW server_version' | grep '^16\.'
psql -XAtf fingerprint.sql | diff expected -
"$OLD/pg_ctl" -D "$HOME/data16" -m fast -w stop
pg_ctl -l "$HOME/server17.log" -w start
pg_isready
pg_ctl -m fast -w stop
STEP
echo "Completed $count administration exercises."
