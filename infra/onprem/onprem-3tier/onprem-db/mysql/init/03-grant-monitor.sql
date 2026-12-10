-- ============================================================
-- 02-create-schema.sql 실행 이후 Grafana 모니터링 계정에
-- replication_heartbeat 테이블 조회(SELECT) 최소 권한 부여
-- ============================================================
GRANT SELECT ON replication_heartbeat TO 'db_monitor'@'%';
FLUSH PRIVILEGES;
