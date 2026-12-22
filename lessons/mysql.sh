exercise 'Inspect the installation' 'Find the MySQL client, confirm the service account and inspect the data volume.' <<'STEP'
id
command -v mysql
mysql -uroot --version
df -h /var/lib/mysql
mysqladmin -uroot ping
STEP

exercise 'Check server health' 'Identify the running release and inspect uptime, connections and buffer pool sizing.' <<'STEP'
mysql -uroot -e "SELECT VERSION(), @@datadir, @@innodb_buffer_pool_size; SHOW GLOBAL STATUS WHERE Variable_name IN ('Uptime','Threads_connected');"
STEP

exercise 'Provision a schema' 'Create an InnoDB inventory table and load 1,000 synthetic rows.' <<'STEP'
mysql -uroot <<'SQL'
CREATE DATABASE warehouse;
USE warehouse;
CREATE TABLE stock (id INT PRIMARY KEY, sku VARCHAR(40), notes TEXT) ENGINE=InnoDB;
INSERT INTO stock WITH RECURSIVE seq AS
(SELECT 1 n UNION ALL SELECT n+1 FROM seq WHERE n<1000)
SELECT n, CONCAT('SKU-',n), REPEAT('x',500) FROM seq;
SQL
test "$(mysql -uroot -Nse 'SELECT COUNT(*) FROM warehouse.stock')" = 1000
STEP

exercise 'Delegate read access' 'Create a locked training account and assign a default read role. Review inherited grants.' <<'STEP'
mysql -uroot <<'SQL'
CREATE ROLE 'reader';
CREATE USER 'auditor'@'localhost' ACCOUNT LOCK;
GRANT SELECT ON warehouse.* TO 'reader';
GRANT 'reader' TO 'auditor'@'localhost';
SET DEFAULT ROLE 'reader' TO 'auditor'@'localhost';
SHOW GRANTS FOR 'auditor'@'localhost' USING 'reader';
SQL
STEP

exercise 'Revoke membership' 'Remove the role and verify that no role edge remains.' <<'STEP'
mysql -uroot -e "REVOKE 'reader' FROM 'auditor'@'localhost'; SHOW GRANTS FOR 'auditor'@'localhost';"
test "$(mysql -uroot -Nse "SELECT COUNT(*) FROM mysql.role_edges WHERE TO_USER='auditor'")" = 0
STEP

exercise 'Tune a lookup' 'Compare EXPLAIN plans before and after adding a unique index.' <<'STEP'
mysql -uroot warehouse <<'SQL'
EXPLAIN SELECT * FROM stock WHERE sku='SKU-200';
CREATE UNIQUE INDEX stock_sku ON stock(sku);
EXPLAIN SELECT * FROM stock WHERE sku='SKU-200';
SQL
STEP

exercise 'Restore a logical backup' 'Dump a consistent InnoDB snapshot and compare table checksums after restoring to a second schema.' <<'STEP'
mysqldump -uroot --single-transaction --no-tablespaces warehouse > stock.sql
du -h stock.sql
mysql -uroot -e 'CREATE DATABASE recovery'
mysql -uroot recovery < stock.sql
a=$(mysql -uroot -Nse 'CHECKSUM TABLE warehouse.stock' | cut -f2)
b=$(mysql -uroot -Nse 'CHECKSUM TABLE recovery.stock' | cut -f2)
echo "$a / $b"
test "$a" != NULL && test "$a" = "$b" || exit 1
STEP

exercise 'Rebuild after a purge' 'Inspect space usage, remove historical records and rebuild the table. Rebuilds can block writers.' <<'STEP'
mysql -uroot warehouse <<'SQL'
SHOW TABLE STATUS LIKE 'stock'\G
DELETE FROM stock WHERE id > 100;
OPTIMIZE TABLE stock;
SHOW TABLE STATUS LIKE 'stock'\G
SQL
test "$(mysql -uroot -Nse 'SELECT COUNT(*) FROM warehouse.stock')" = 100
STEP

exercise 'Recover missing records' 'Reconcile the damaged inventory against the restored backup inside a transaction.' <<'STEP'
mysql -uroot warehouse <<'SQL'
START TRANSACTION;
INSERT INTO stock SELECT * FROM recovery.stock WHERE id > 100;
SELECT ROW_COUNT() AS restored;
COMMIT;
CHECK TABLE stock;
SQL
test "$(mysql -uroot -Nse 'SELECT COUNT(*) FROM warehouse.stock')" = 1000
STEP

exercise 'Recover the last clean backup' 'The latest inventory dump is missing. Check every row before accepting a restore. Which stock entry needs replay?' <<'STEP'
mkdir recovery_drill
cd recovery_drill
sql() { mysql -uroot -Ns -e "$1"; }
dump() { mysqldump -uroot --single-transaction --no-tablespaces --set-gtid-purged=OFF "$1" stock > "$2.sql"; }
snapshot() { sql "SELECT id,HEX(sku),HEX(notes) FROM $1.stock ORDER BY id"; }

# Save independent evidence and restore a working copy from the first dump.
snapshot warehouse > expected
test "$(wc -l < expected)" -eq 1000
dump warehouse 01
sql 'CREATE DATABASE incident_copy'
mysql -uroot incident_copy < 01.sql
snapshot incident_copy | cmp expected -
sql "UPDATE incident_copy.stock SET notes='bad import' WHERE id=10"
dump incident_copy 02
sql "INSERT INTO incident_copy.stock VALUES (1001,'SKU-1001','late arrival')"
dump incident_copy 03
sql 'DROP DATABASE incident_copy'
test -s 03.sql
rm 03.sql

selected=none
for point in 03 02 01; do
  if [ ! -f "$point.sql" ]; then
    echo "$point: missing"
    continue
  fi
  sql 'CREATE DATABASE rescue_stock'
  mysql -uroot rescue_stock < "$point.sql"
  snapshot rescue_stock > "$point.actual"
  rows=$(wc -l < "$point.actual")
  if cmp -s expected "$point.actual"; then
    selected=$point
    echo "$point: $rows rows, data verified"
    break
  fi
  echo "$point: $rows rows, rejected after data checks"
  sql 'DROP DATABASE rescue_stock'
done
test "$selected" = 01
test "$(wc -l < 02.actual)" -eq 1000
snapshot warehouse | cmp expected -
echo "Recovered 01 in rescue_stock.stock. SKU-1001 requires replay."
STEP
