# DBA Ops Lab

Practice a PostgreSQL maintenance window from a Linux terminal. You take an empty Debian sandbox through installation, access provisioning, space reclamation, backup, patching, upgrade and fallback. Each exercise shows the commands before you run them. The next exercise uses the system you just changed.

## Start here

Install Python 3.10+ and start Docker Desktop in Linux container mode or a local Docker Engine. Extract the ZIP and open a terminal in the directory containing this file. Allow several GB for the first build.

| Mode | macOS / Linux | Windows PowerShell |
| --- | --- | --- |
| Guided workshop | `python3 lab.py` | `py -3 lab.py` |
| Automated verification | `python3 lab.py verify` | `py -3 lab.py verify` |

Press **Enter** to run the displayed commands. Press **s** to open a Bash shell as the container's postgres user. Type **exit** to return to the same prompt. Use **q** to discard the session. Run the workshop from the beginning if you change state in the shell and a later step fails.

Try these commands at the start of exercise 10, after the restore rehearsal.

```bash
whoami
df -h .
du -sh data16 orders.dump
tail -10 server16.log
pg_ctl status
pg_restore --list orders.dump | head
psql -c '\du'
psql -c '\dt+'
exit
```

## Maintenance plan

| Exercise | Task | Evidence to inspect |
| --- | --- | --- |
| 01 | Inspect Debian, disk and account | Identity and free space |
| 02 | Install prebuilt 16.8 binaries from staged media | Binary version and release symlink |
| 03 | Initialize a private cluster | Data directory permissions and socket settings |
| 04 | Start the service and create orders | Server log and readiness |
| 05 | Load 100,000 synthetic events | Table and index size |
| 06–07 | Create a login and group, grant read access, revoke membership | Effective privileges before and after revocation |
| 08 | Purge old rows and compare two vacuum operations | Remaining row count and bytes returned to disk |
| 09 | Back up and restore to another database | Ordered row fingerprint |
| 10 | Replace 16.8 with a newer 16.x binary distribution | Running version and data fingerprint |
| 11–12 | Check compatibility and upgrade to 17 in copy mode | Upgrade report and intact old cluster |
| 13 | Refresh statistics and verify data and access | Running major version, fingerprint and revoked privileges |
| 14 | Rehearse fallback and return to 17 | Old-cluster data and final readiness |

## Scope and cleanup

This is a disposable training environment. PostgreSQL 16.8 is deliberately old. The container runs with networking disabled, no published ports, no host directory mounts and a private Unix socket. The initial image build downloads PostgreSQL images. The launcher removes the practice container and anonymous volumes on normal exit. All practice data and backups disappear with it. To remove the local workshop image afterward, run `docker image rm dba-ops-lab:local`. Docker may retain build cache.

The workshop uses prebuilt binaries and pg_ctl. It does not exercise OS package management, systemd, external authentication or physical disk resizing. Access tests use SET ROLE and privilege checks. The fallback assumes no application writes after cutover. A real maintenance window requires a separately tested recovery plan. VACUUM FULL blocks access and needs free disk for a rewrite.

## Verification

Tested on Docker Desktop on an Apple Silicon Mac. All 14 exercises passed with PostgreSQL 16.8 → 16.16 → 17.12. The sample relation went from 32,636,928 bytes to 3,293,184 bytes after the purge and rewrite. Versions and sizes can vary. Use `python3 lab.py verify --refresh` to fetch updated 16 and 17 images. Windows host execution has not been verified.
