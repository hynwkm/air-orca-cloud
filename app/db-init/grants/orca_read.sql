-- Customer search/seat lookup. No write, DDL, or account-management privileges.
GRANT SELECT ON airline.flight TO 'orca_read' @'%';

GRANT SELECT ON airline.flight_seat TO 'orca_read' @'%';

-- Inventory queries need the seat and its deadline, never the booking owner.
GRANT
SELECT (
        flight_id, seat_no, expires_at
    ) ON airline.seat_hold TO 'orca_read' @'%';

GRANT SELECT ON airline.reservation TO 'orca_read' @'%';

GRANT SELECT ON airline.reservation_item TO 'orca_read' @'%';