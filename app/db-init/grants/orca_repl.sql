-- PyMySQL template: %s is bound to REPLICATION_HOST, not a SQL wildcard.
-- Run on Aurora (source). No application-table DML privileges are needed.
GRANT REPLICATION SLAVE, REPLICATION CLIENT ON *.* TO 'orca_repl'@%s;
