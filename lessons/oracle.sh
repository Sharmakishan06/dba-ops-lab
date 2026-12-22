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

