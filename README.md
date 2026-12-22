# DBA Ops Lab

Practice 35 administration exercises across PostgreSQL, MySQL and Oracle in disposable Linux containers. The browser includes an interactive Bash terminal with command history, tab completion and live output.

## Set up the browser lab

### 1. Prepare your computer

Use **Python 3.10 or newer**, a local Docker engine and a browser. Allow several GB of free space and internet access for the first image build. You do not need to install the databases on your computer.

| Platform | Setup |
| --- | --- |
| macOS | Install [Python](https://www.python.org/downloads/macos/) and [Docker Desktop](https://www.docker.com/products/docker-desktop/). Open Docker Desktop and wait for the engine to start. |
| Linux | Install Python 3 and [Docker Engine](https://docs.docker.com/engine/install/). Check that your user can run Docker. |
| Windows | Use a Linux shell in WSL2 with Docker Desktop integration enabled. Run all commands inside WSL. This path is untested. Native Windows Python lacks the required Unix terminal APIs. |

In Terminal, check both prerequisites.

```sh
python3 --version
docker info
```

Look for a **Server** section in the Docker output. If Docker cannot connect, start the engine and try again. If your Mac defaults to an older Python, use `python3.12` below after installing it.

### 2. Get the project

With Git installed, run both commands.

```sh
git clone https://github.com/Sharmakishan06/dba-ops-lab.git
cd dba-ops-lab
```

Alternatively, select **Code → Download ZIP** on the [repository page](https://github.com/Sharmakishan06/dba-ops-lab), extract the archive and open Terminal inside `dba-ops-lab-main`. You should see `serve.py` in that folder.

![GitHub Code menu with Download ZIP at the bottom](docs/download.png)

### 3. Launch the browser

```sh
python3 serve.py
```

Leave Terminal running. The server opens your default browser. To choose Chrome yourself, start with `python3 serve.py --no-open` instead. Copy the complete private URL printed in Terminal, including everything after `#`, into Chrome on the same computer. The key disappears from the address bar after loading. Each restart creates a new link. Keep it private because it gives access to a shell.

### 4. Start a sandbox

Choose **Oracle** to follow these screenshots, then click **Start sandbox**. The first launch downloads and builds the image. Wait for **Connected** and a Bash prompt. MySQL and PostgreSQL use the same controls.

![Oracle selected with Start sandbox in the top right and the terminal stopped](docs/start.png)

### 5. Check the live terminal

Click the dark terminal area. Type this command and press Enter.

```sh
whoami && ps -ef | grep '[p]mon'
```

You should see the Linux user `oracle` and the Oracle process monitor, such as `db_pmon_FREE`. The process ID will vary. Try `dba-tools` for a command reference or `dba-check` to run 104 Linux checks.

![Connected Oracle terminal showing the service account and PMON process](docs/shell.png)

### 6. Preview and run the first exercise

Click **View commands** to inspect the Bash and SQL that will run. Close the preview when ready.

![First exercise preview showing Linux commands and SQL*Plus checks](docs/preview.png)

At an empty Bash prompt, click **Run exercise** or type `next`. Look for **PASS**, a check mark and the progress counter **1 / 10**. The next exercise is selected automatically. Manually typed commands do not earn marks and can change the starting state for later exercises.

![Successful first Oracle exercise and the second exercise selected](docs/passed.png)

### 7. Switch engines or finish

Exit any SQL client to return to Bash. **Stop sandbox** removes the container and discards its data. Switching engines also asks you to discard the current sandbox. Choose another engine and start again, or press **Ctrl+C** in the original server terminal to quit. Closing the browser alone leaves the sandbox running. Use one tab. If you refresh, starting again may prompt you to remove the previous session.

## Workshop catalog

| Engine | Exercises | What you practice |
| --- | ---: | --- |
| PostgreSQL 16 → 17 | 15 | Install binaries, manage access, reclaim space, test recovery, patch, upgrade and fall back |
| MySQL 8.4 | 10 | Health checks, InnoDB provisioning, roles, index plans, logical backup, table maintenance and recovery from a verified backup |
| Oracle Free | 10 | Inspect FREEPDB1 and SQL patch history, manage tablespaces, quotas and roles, resize a datafile, shrink a segment, gather statistics and recover a clean table |

MySQL and Oracle start from initialized images. Only PostgreSQL includes binary installation, patching and major upgrade. On MySQL try `mysql -uroot -e 'SHOW DATABASES'`. The Oracle image build installs `procps-ng`. In the Oracle shell, run `ps -ef | grep '[p]mon'` to find the instance monitor without matching grep itself. On Oracle try `sqlplus / as sysdba`, then `show pdbs` and `exit`. For PostgreSQL, complete exercise 4 before connecting with `psql`.

## Recover the last clean backup

All three engines now include this drill as exercise 10. [Jump to MySQL and Oracle](#mysql-and-oracle-recovery-drills).

### PostgreSQL recovery drill

**PostgreSQL exercise 10** asks which backup you would trust when the newest one disappears. Start PostgreSQL and complete exercises 1–9 in order. Exercise 9 creates `orders.dump` and records a fingerprint of the ordered event data separately in `expected`.

Select **View commands** before running exercise 10. Look for the bad import and the late arrival. Predict which dump will pass and which event will need replay. Click **Run exercise** to stage the incident in a separate database and restore candidates in reverse order.

| Recovery point | Observation | Decision |
| --- | --- | --- |
| 03 | The newest dump is deliberately removed after creation. | Skip the missing file. |
| 02 | The restore succeeds and all 10,000 rows exist, but event 10 has the wrong payload. | Reject the copy because the fingerprint differs. |
| 01 | Both the row count and the fingerprint match the known clean baseline. | Keep this copy in `rescue_orders`. |

Before starting exercise 11, inspect the evidence yourself in Bash.

```bash
ls -lh recovery_drill
cat expected recovery_drill/02.actual recovery_drill/01.actual
psql -d rescue_orders -c "SELECT id, payload = repeat(md5(id::text), 8) AS valid FROM events WHERE id IN (10, 100001)"
```

The first and last fingerprints should match. Event 10 should be valid. Event 100001 is absent because it arrived after the clean snapshot. Record it for replay from an independent source. The lab does not replay it automatically.

This drill uses logical dumps. It leaves the original `orders` database and `orders.dump` intact. It does not simulate physical block repair or use WAL for point-in-time recovery. The comparison assumes a known expected dataset. In a changing database, investigate differences against the expected transactions for each recovery point.

To repeat the automated browser test with Chrome and Playwright installed, run `python3 browser_test.py postgres`.

### MySQL and Oracle recovery drills

Select **MySQL** or **Oracle**, complete exercises 1–9, then choose **Recover the last clean backup**. Before you click **Run exercise**, predict whether a successful restore with the right row count is enough to reopen the database.

Each sandbox saves an ordered copy of the original rows as independent evidence. The drill restores backup 01 into a scratch table, changes one value in row 10, writes backup 02, adds a late record and writes backup 03. It removes only the newest drill file. A restore of 02 succeeds with the expected number of rows, but its contents differ. The drill discards that restore and keeps 01 only after all rows match. If no copy matches, the exercise fails.

| Engine | Backup format | Untouched source | Verified recovery | Missing record |
| --- | --- | --- | --- | --- |
| MySQL | Single-table SQL dump | `warehouse.stock` | `rescue_stock.stock` (1,000 rows) | SKU-1001 |
| Oracle | Oracle Data Pump external table file | `OPS_OWNER.ORDERS` | `OPS_OWNER.RESCUE_ORDERS` (500 rows) | Order 501 |

At the Bash prompt, compare the evidence. The first command should report a difference. The second should print `Clean match`.

```bash
cmp recovery_drill/expected recovery_drill/02.actual
cmp recovery_drill/expected recovery_drill/01.actual && echo 'Clean match'
```

On **MySQL**, inspect the repaired notes and look for the late SKU.

```bash
mysql -uroot -e "SELECT id,sku,LENGTH(notes) FROM rescue_stock.stock WHERE id IN (10,1001)"
```

![MySQL recovery rejecting backup 02 and verifying 1,000 restored rows](docs/mysql-recovery.png)

On **Oracle**, inspect the recovered order in the pluggable database.

```bash
sqlplus -s -L / as sysdba <<'SQL'
alter session set container=FREEPDB1;
select id,length(details) from ops_owner.rescue_orders where id in (10,501);
exit
SQL
```

![Oracle recovery rejecting backup 02 and verifying 500 restored rows](docs/oracle-recovery.png)

Only row 10 should appear, with length 500 on MySQL or 200 on Oracle. The later record needs independent replay. These are table-level recovery exercises with synthetic data. They do not use MySQL binary logs or Oracle RMAN. Run `python3 browser_test.py mysql` or `python3 browser_test.py oracle` for the corresponding end-to-end test.

## Linux tools in every sandbox

Type `dba-tools` in Bash for a quick reference or `dba-check` to run 104 smoke checks as your sandbox user. The first build needs internet access to fetch distribution packages. Previously running containers keep their original tools. Start a new sandbox from the updated server to get the changes.

| Task | Examples |
| --- | --- |
| Check processes | `ps -ef`, `pgrep -af mysqld`, `top`, `lsof -p $$` |
| Monitor resource pressure | `free -m`, `vmstat 1 3`, `mpstat -P ALL 1 2`, `pidstat 1 3`, `sar -u 1 3` |
| Inspect disk and filesystem usage | `df -h`, `df -i`, `du -sh .`, `iostat -xz 1 3`, `lsblk`, `findmnt` |
| Inspect network state | `ip addr`, `ss -lnt`, `netstat -an`, `ping -c 1 127.0.0.1` |
| Review logs and configuration | `grep`, `awk`, `sed`, `tail`, `less`, `vim`, `nano`, `jq` |
| Manage backups | `tar`, `gzip`, `zip`, `unzip`, `rsync`, `sha256sum` |

[Check script](check-tools.sh) lists the exact commands and flags. It uses temporary files and loopback traffic. Some checks use help or version output, including editors, tracing and external network clients. Docker may restrict tracing, raw device access and NUMA information. CPU and disk statistics can reflect the Docker VM. Use live `sar` samples because historical collection is not configured. No host service manager or elevated shell access is required.

## Boundaries and testing

Use a trusted local computer and synthetic data. The private link grants shell access to the training container. Never share it, expose the server or mount real database files. No database ports or host directories are published. PostgreSQL and MySQL run without networking. Oracle requires a private IP, so it gets a dedicated internal Docker network. MySQL uses a passwordless local root socket with TCP disabled. Oracle permits local SYSDBA. These settings are for disposable labs only.

The training images are `mysql:8.4`, `gvenzl/oracle-free:23-slim` and the PostgreSQL images in the Dockerfile. Each has its own distribution terms. Image downloads and Docker build cache persist after cleanup. A forced server termination may leave containers named `ops-web-*`. Inspect them with `docker ps -a` before removing only your own practice container.

Run `python3 workshop.py` for all three live suites or append one engine name (`postgres`, `mysql`, `oracle`). For optional end-to-end tests install Playwright in a separate Python environment with Google Chrome available and run `python3 browser_test.py`.

Terminal assets are bundled locally: xterm.js 5.5.0 and its fit addon 0.10.0. See [xterm license](web/xterm/LICENSE) and [addon license](web/addon-fit/LICENSE).

## PostgreSQL command-line alternative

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

### Maintenance plan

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
| 10 | Recover the last clean backup | Missing archive, rejected fingerprint and verified restore |
| 11 | Replace 16.8 with a newer 16.x binary distribution | Running version and data fingerprint |
| 12–13 | Check compatibility and upgrade to 17 in copy mode | Upgrade report and intact old cluster |
| 14 | Refresh statistics and verify data and access | Running major version, fingerprint and revoked privileges |
| 15 | Rehearse fallback and return to 17 | Old-cluster data and final readiness |

### Scope and cleanup

This is a disposable training environment. PostgreSQL 16.8 is deliberately old. The container runs with networking disabled, no published ports, no host directory mounts and a private Unix socket. The initial image build downloads PostgreSQL images. The launcher removes the practice container and anonymous volumes on normal exit. All practice data and backups disappear with it. To remove the local workshop image afterward, run `docker image rm dba-ops-lab:local`. Docker may retain build cache.

The workshop uses prebuilt binaries and pg_ctl. It does not exercise OS package management, systemd, external authentication or physical disk resizing. Access tests use SET ROLE and privilege checks. The fallback assumes no application writes after cutover. A real maintenance window requires a separately tested recovery plan. VACUUM FULL blocks access and needs free disk for a rewrite.

### Verification

Tested on Docker Desktop on an Apple Silicon Mac. All 15 exercises passed with PostgreSQL 16.8 → 16.16 → 17.12. The sample relation went from 32,636,928 bytes to 3,293,184 bytes after the purge and rewrite. Versions and sizes can vary. Use `python3 lab.py verify --refresh` to fetch updated 16 and 17 images. Windows host execution has not been verified.

## License

DBA Ops Lab is available under the [MIT License](LICENSE). Bundled terminal libraries retain their own license notices. Database images and third-party packages are distributed separately under their respective terms.
