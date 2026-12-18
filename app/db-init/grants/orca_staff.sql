-- Staff portal: lookup, reservation cancellation/seat changes, and audit records.
-- New reservations and flight/seat inventory administration are not enabled.
GRANT SELECT ON airline.flight TO 'orca_staff' @'%';

GRANT SELECT ON airline.flight_seat TO 'orca_staff' @'%';

GRANT SELECT, UPDATE ON airline.reservation TO 'orca_staff' @'%';

GRANT
SELECT,
UPDATE ON airline.reservation_item TO 'orca_staff' @'%';

GRANT SELECT, INSERT ON airline.operation_log TO 'orca_staff' @'%';

GRANT SELECT ON airline.replication_heartbeat TO 'orca_staff' @'%';