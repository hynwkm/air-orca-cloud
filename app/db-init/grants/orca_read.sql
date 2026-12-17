-- Customer search/seat lookup. No write, DDL, or account-management privileges.
GRANT SELECT ON airline.flight TO 'orca_read' @'%';

GRANT SELECT ON airline.flight_seat TO 'orca_read' @'%';

GRANT SELECT ON airline.reservation TO 'orca_read' @'%';

GRANT SELECT ON airline.reservation_item TO 'orca_read' @'%';