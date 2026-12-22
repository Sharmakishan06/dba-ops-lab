exercise 'Inspect Oracle Free' 'Locate SQL*Plus and identify the active instance, version and pluggable database.' <<'STEP'
id
command -v sqlplus
ps -ef | grep '[p]mon'
df -h /opt/oracle/oradata
sqlplus -s -L / as sysdba <<'SQL'
whenever oserror exit failure
whenever sqlerror exit failure rollback
set linesize 160 pagesize 40
alter session set container=FREEPDB1;
select instance_name, version, status from v$instance;
show con_name
select name, open_mode from v$pdbs;
exit
SQL
STEP

exercise 'Audit the patch inventory' 'Review the database release and SQL patch history before planning maintenance.' <<'STEP'
sqlplus -s -L / as sysdba <<'SQL'
whenever oserror exit failure
whenever sqlerror exit failure rollback
set linesize 160 pagesize 40
alter session set container=FREEPDB1;
select banner_full from v$version;
select patch_id, action, status, action_time from dba_registry_sqlpatch order by action_time;
exit
SQL
STEP

exercise 'Create a tablespace' 'Use Oracle managed files to provision a bounded training tablespace.' <<'STEP'
sqlplus -s -L / as sysdba <<'SQL'
whenever oserror exit failure
whenever sqlerror exit failure rollback
set linesize 160 pagesize 40
alter session set container=FREEPDB1;
alter session set db_create_file_dest='/opt/oracle/oradata';
create tablespace ops_data datafile size 16M autoextend on next 4M maxsize 64M;
select tablespace_name, bytes/1048576 mb, autoextensible from dba_data_files where tablespace_name='OPS_DATA';
exit
SQL
STEP

exercise 'Provision a schema' 'Set a quota and grant only session and table creation permissions to a locked training user.' <<'STEP'
sqlplus -s -L / as sysdba <<'SQL'
whenever oserror exit failure
whenever sqlerror exit failure rollback
set linesize 160 pagesize 40
alter session set container=FREEPDB1;
create user ops_owner no authentication default tablespace ops_data quota 12M on ops_data account lock;
grant create session, create table to ops_owner;
create table ops_owner.orders as select level id, rpad('x',200,'x') details from dual connect by level <= 10000;
select segment_name, tablespace_name, bytes from dba_segments where owner='OPS_OWNER';
exit
SQL
STEP

exercise 'Grant reporting access' 'Use a role to delegate SELECT on one table to an account without password authentication.' <<'STEP'
sqlplus -s -L / as sysdba <<'SQL'
whenever oserror exit failure
whenever sqlerror exit failure rollback
set linesize 160 pagesize 40
alter session set container=FREEPDB1;
create user ops_reader no authentication;
create role ops_report;
grant select on ops_owner.orders to ops_report;
grant ops_report to ops_reader;
select grantee, granted_role from dba_role_privs where grantee='OPS_READER';
exit
SQL
STEP

exercise 'Remove reporting access' 'Revoke membership and fail the exercise if the direct role remains.' <<'STEP'
sqlplus -s -L / as sysdba <<'SQL'
whenever oserror exit failure
whenever sqlerror exit failure rollback
set linesize 160 pagesize 40
alter session set container=FREEPDB1;
revoke ops_report from ops_reader;
declare n number;
begin
 select count(*) into n from dba_role_privs where grantee='OPS_READER' and granted_role='OPS_REPORT';
 if n != 0 then raise_application_error(-20001,'Role still present'); end if;
end;
/
exit
SQL
STEP

exercise 'Resize a datafile' 'Find the file ID, expand it to 32 MiB and review free space.' <<'STEP'
sqlplus -s -L / as sysdba <<'SQL'
whenever oserror exit failure
whenever sqlerror exit failure rollback
set linesize 160 pagesize 40
alter session set container=FREEPDB1;
declare f number;
begin
 select file_id into f from dba_data_files where tablespace_name='OPS_DATA';
 execute immediate 'alter database datafile '||f||' resize 32M';
end;
/
select file_id, bytes/1048576 mb from dba_data_files where tablespace_name='OPS_DATA';
select sum(bytes)/1048576 free_mb from dba_free_space where tablespace_name='OPS_DATA';
exit
SQL
STEP

exercise 'Reclaim segment space' 'Inspect allocated bytes before and after a purge and online segment shrink.' <<'STEP'
sqlplus -s -L / as sysdba <<'SQL'
whenever oserror exit failure
whenever sqlerror exit failure rollback
set linesize 160 pagesize 40
alter session set container=FREEPDB1;
select bytes from dba_segments where owner='OPS_OWNER';
delete from ops_owner.orders where id>500;
commit;
alter table ops_owner.orders enable row movement;
alter table ops_owner.orders shrink space;
alter table ops_owner.orders disable row movement;
select bytes from dba_segments where owner='OPS_OWNER';
exit
SQL
STEP

exercise 'Refresh optimizer statistics' 'Gather statistics and validate the remaining population.' <<'STEP'
sqlplus -s -L / as sysdba <<'SQL'
whenever oserror exit failure
whenever sqlerror exit failure rollback
set linesize 160 pagesize 40
alter session set container=FREEPDB1;
exec dbms_stats.gather_table_stats('OPS_OWNER','ORDERS');
select num_rows, last_analyzed from dba_tables where owner='OPS_OWNER';
declare n number;
begin
 select count(*) into n from ops_owner.orders;
 if n != 500 then raise_application_error(-20002,'Unexpected population'); end if;
end;
/
exit
SQL
STEP

exercise 'Recover the last clean backup' 'The newest Oracle Data Pump file is lost. Test the remaining copies in FREEPDB1 and identify the order that needs replay.' <<'STEP'
mkdir recovery_drill
cd recovery_drill
sql() {
  sqlplus -s -L / as sysdba <<SQL
whenever oserror exit failure
whenever sqlerror exit failure rollback
set heading off feedback off pagesize 0 linesize 1000 trimspool on trimout on tab off
alter session set container=FREEPDB1;
$1
exit
SQL
}
snapshot() {
  sql "select to_char(id,'FM999999')||':'||rawtohex(details) from ops_owner.$1 order by id;"
}
dump() {
  sql "create table ops_owner.archive_$1 organization external
       (type oracle_datapump default directory ops_drill_dir location ('$1.dmp'))
       as select id, details from ops_owner.incident_orders;"
  test -s "$1.dmp"
}

# Restore the source into a scratch table before creating the incident.
sql "create directory ops_drill_dir as '/tmp/workshop/recovery_drill';
     grant read, write on directory ops_drill_dir to ops_owner;
     create table ops_owner.incident_orders as select * from ops_owner.orders;"
snapshot orders > expected
test "$(wc -l < expected)" -eq 500
dump 01
sql "drop table ops_owner.incident_orders purge;
     create table ops_owner.incident_orders as select * from ops_owner.archive_01;"
snapshot incident_orders | cmp expected -
sql "update ops_owner.incident_orders set details='bad import' where id=10;
     commit;"
dump 02
sql "insert into ops_owner.incident_orders values (501,'late arrival');
     commit;"
dump 03
sql "drop table ops_owner.incident_orders purge;"
rm 03.dmp

selected=none
for point in 03 02 01; do
  if [ ! -f "$point.dmp" ]; then
    echo "$point: missing"
    continue
  fi
  sql "create table ops_owner.rescue_orders as select * from ops_owner.archive_$point;"
  snapshot rescue_orders > "$point.actual"
  rows=$(wc -l < "$point.actual")
  if cmp -s expected "$point.actual"; then
    selected=$point
    echo "$point: $rows rows, data verified"
    break
  fi
  echo "$point: $rows rows, rejected after data checks"
  sql "drop table ops_owner.rescue_orders purge;"
done
sql "drop table ops_owner.archive_03;
     drop table ops_owner.archive_02;
     drop table ops_owner.archive_01;
     drop directory ops_drill_dir;"
test "$selected" = 01
test "$(wc -l < 02.actual)" -eq 500
snapshot orders | cmp expected -
echo "Recovered 01 in OPS_OWNER.RESCUE_ORDERS. Order 501 requires replay."
STEP
