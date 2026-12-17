-- Reservation/payment worker. Cancellation updates status, never deletes rows.
GRANT SELECT ON airline.flight TO 'orca_write' @'%';

GRANT SELECT ON airline.flight_seat TO 'orca_write' @'%';

GRANT
SELECT,
INSERT
,
UPDATE ON airline.reservation TO 'orca_write' @'%';

GRANT
SELECT,
INSERT
,
UPDATE ON airline.reservation_item TO 'orca_write' @'%';

GRANT
SELECT,
INSERT
,
UPDATE ON airline.booking_request TO 'orca_write' @'%';
-- Completed operation history is append-only for application accounts.
GRANT SELECT, INSERT ON airline.operation_log TO 'orca_write' @'%';