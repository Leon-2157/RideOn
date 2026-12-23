package main

import (
	"context"
	"database/sql"
	"errors"
	"time"

	"github.com/go-sql-driver/mysql"
)

const confirmedPartSQL = `rp.state='SUCCESS_SIMULATED' AND rp.amount>0 AND rp.refunded_before>=0
	AND NULLIF(rp.simulator_reference,'') IS NOT NULL AND rp.confirmed_at IS NOT NULL`

func (op refundOperation) fits() bool {
	return op.Before >= 0 && op.Amount > 0 && op.Amount < op.Received && op.Amount <= op.Received-op.Before
}

// The case is locked. Exactly one unfinished intent can exist for this event;
// neither a timeout nor an intervening restart releases its reservation.
func (op *refundOperation) reservePart(ctx context.Context, tx *sql.Tx, state string) (string, error) {
	var total, pending int64
	err := tx.QueryRowContext(ctx, `SELECT COALESCE(SUM(IF(`+confirmedPartSQL+`,rp.amount,0)),0),
		COUNT(*)-COUNT(IF(`+confirmedPartSQL+`,1,NULL)) FROM order_refund_parts rp WHERE rp.payment_event_id=?`, op.Event).
		Scan(&total, &pending)
	if err != nil {
		return "", err
	}
	var event, actor, partState string
	var amount int64
	var ref sql.NullString
	var confirmed sql.NullTime
	err = tx.QueryRowContext(ctx, `SELECT payment_event_id,requested_by,amount,refunded_before,state,simulator_reference,confirmed_at,attempt_count
		FROM order_refund_parts WHERE idempotency_key=?`, op.Key).
		Scan(&event, &actor, &amount, &op.Before, &partState, &ref, &confirmed, &op.Attempt)
	if errors.Is(err, sql.ErrNoRows) {
		op.Before, op.Attempt = total, 1
		if pending != 0 || !op.fits() || (total == 0 && state != "REVIEW") || (total != 0 && state != "PARTIAL_SIMULATED") {
			return "", errRefundConflict
		}
		_, err = tx.ExecContext(ctx, `INSERT INTO order_refund_parts(payment_event_id,idempotency_key,requested_by,amount,refunded_before)
			VALUES(?,?,?,?,?)`, op.Event, op.Key, op.Actor, op.Amount, op.Before)
		var dbErr *mysql.MySQLError
		if errors.As(err, &dbErr) && dbErr.Number == 1062 {
			return "", errRefundConflict
		}
		return "", err
	}
	if err != nil {
		return "", err
	}
	if event != op.Event || actor != op.Actor || amount != op.Amount || !op.fits() {
		return "", errRefundConflict
	}
	if partState == "SUCCESS_SIMULATED" && paymentToken.MatchString(ref.String) && !confirmed.Time.IsZero() && total >= op.Before+amount && total <= op.Received {
		return ref.String, nil
	}
	if pending != 1 || total != op.Before || ref.Valid || confirmed.Valid || partState != state || (state != "UNKNOWN" && state != "PROCESSING") {
		return "", errRefundConflict
	}
	op.Attempt++
	_, err = tx.ExecContext(ctx, `UPDATE order_refund_parts SET state='PROCESSING',attempt_count=attempt_count+1,last_attempt_at=CURRENT_TIMESTAMP(6)
		WHERE idempotency_key=?`, op.Key)
	return "", err
}

// Late failures cannot downgrade confirmed evidence or a later retry. A duplicate
// success must match the original proof and must not overwrite the next case state.
func (op refundOperation) finish(ctx context.Context, db *sql.DB, proof *refundEvidence) error {
	tx, err := db.BeginTx(ctx, &sql.TxOptions{Isolation: sql.LevelReadCommitted})
	if err != nil {
		return err
	}
	defer tx.Rollback()
	var state string
	if err = tx.QueryRowContext(ctx, `SELECT state FROM order_refund_cases WHERE payment_event_id=? FOR UPDATE`, op.Event).Scan(&state); err != nil {
		return err
	}
	var ref sql.NullString
	var at sql.NullTime
	var attempt int64
	if op.Key == "" {
		err = tx.QueryRowContext(ctx, `SELECT simulator_reference,confirmed_at FROM order_refund_operations WHERE payment_event_id=? AND amount=? FOR UPDATE`, op.Event, op.Amount).
			Scan(&ref, &at)
	} else {
		err = tx.QueryRowContext(ctx, `SELECT simulator_reference,confirmed_at,attempt_count FROM order_refund_parts
			WHERE payment_event_id=? AND idempotency_key=? AND requested_by=? AND amount=? AND refunded_before=? FOR UPDATE`,
			op.Event, op.Key, op.Actor, op.Amount, op.Before).Scan(&ref, &at, &attempt)
	}
	if err != nil {
		return err
	}
	if ref.Valid || at.Valid {
		if proof == nil || (proof.ID == ref.String && at.Time.Equal(proof.Confirmed.UTC().Truncate(time.Microsecond))) {
			return nil
		}
		return errRefundConflict
	}
	if state != "PROCESSING" && state != "UNKNOWN" {
		return errRefundConflict
	}
	next := "UNKNOWN"
	if proof == nil {
		if attempt != op.Attempt {
			return nil
		}
		if op.Key != "" {
			_, err = tx.ExecContext(ctx, `UPDATE order_refund_parts SET state='UNKNOWN' WHERE idempotency_key=?`, op.Key)
		}
	} else {
		next = op.caseState()
		if op.Key == "" {
			_, err = tx.ExecContext(ctx, `UPDATE order_refund_operations SET simulator_reference=?,confirmed_at=? WHERE payment_event_id=?`, proof.ID, proof.Confirmed.UTC(), op.Event)
		} else {
			_, err = tx.ExecContext(ctx, `UPDATE order_refund_parts SET state='SUCCESS_SIMULATED',simulator_reference=?,confirmed_at=? WHERE idempotency_key=?`, proof.ID, proof.Confirmed.UTC(), op.Key)
		}
	}
	if err != nil {
		return err
	}
	if _, err = tx.ExecContext(ctx, `UPDATE order_refund_cases SET state=? WHERE payment_event_id=?`, next, op.Event); err != nil {
		return err
	}
	return tx.Commit()
}
