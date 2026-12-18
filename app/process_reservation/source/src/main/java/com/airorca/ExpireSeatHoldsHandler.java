package com.airorca;

import java.sql.Connection;
import java.sql.SQLException;
import java.util.Map;

import com.airorca.common.DatabaseConnection;
import com.amazonaws.services.lambda.runtime.Context;
import com.amazonaws.services.lambda.runtime.RequestHandler;

/** Periodically release abandoned bookings, including those whose seats were reclaimed. */
public final class ExpireSeatHoldsHandler implements RequestHandler<Map<String, Object>, Integer> {

    @Override
    public Integer handleRequest(Map<String, Object> event, Context context) {
        try (Connection db = DatabaseConnection.getConnection()) {
            return expireBatch(db);
        } catch (SQLException failure) {
            throw new IllegalStateException("Seat hold cleanup failed", failure);
        }
    }

    static int expireBatch(Connection db) throws SQLException {
        // All seats in a booking have the same deadline. Lock the booking first,
        // just like the payment worker. Skip requests currently being confirmed.
        String candidates = """
                SELECT b.cognito_sub, b.request_id
                FROM booking_request b
                WHERE b.status = 'PAYMENT_PENDING'
                  AND NOT EXISTS (
                      SELECT 1 FROM seat_hold h
                      WHERE h.cognito_sub = b.cognito_sub AND h.request_id = b.request_id
                        AND h.expires_at > UTC_TIMESTAMP(6)
                  )
                ORDER BY b.updated_at
                LIMIT 200 FOR UPDATE SKIP LOCKED
                """;
        String release = """
                DELETE FROM seat_hold
                WHERE cognito_sub = ? AND request_id = ? AND expires_at <= UTC_TIMESTAMP(6)
                """;
        String expire = """
                UPDATE booking_request
                SET status = 'EXPIRED',
                    result_data = JSON_OBJECT('request_id', request_id, 'status', 'EXPIRED')
                WHERE cognito_sub = ? AND request_id = ? AND status = 'PAYMENT_PENDING'
                """;
        db.setTransactionIsolation(Connection.TRANSACTION_READ_COMMITTED);
        db.setAutoCommit(false);
        try (var select = db.prepareStatement(candidates);
                var delete = db.prepareStatement(release);
                var update = db.prepareStatement(expire)) {
            int count = 0;
            try (var rows = select.executeQuery()) {
                while (rows.next()) {
                    for (var statement : java.util.List.of(delete, update)) {
                        statement.setString(1, rows.getString("cognito_sub"));
                        statement.setString(2, rows.getString("request_id"));
                        statement.addBatch();
                    }
                    count++;
                }
            }
            if (count > 0) {
                delete.executeBatch();
                update.executeBatch();
            }
            db.commit();
            return count;
        } catch (SQLException | RuntimeException failure) {
            db.rollback();
            throw failure;
        }
    }
}
