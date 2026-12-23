package qris

import (
	"context"
	"crypto/rand"
	"database/sql"
	"errors"
	"math"
	"math/big"
)

// NonTopupPredicate identifies rows whose nominal cannot be matched to a driver top-up,
// even after expiry: a provider notification may still be paying the old bill.
const NonTopupPredicate = `purpose IS NULL OR purpose <> 'DRIVER_TOPUP' OR order_id IS NOT NULL OR UPPER(TRIM(reference_id)) LIKE 'QA-ORDER-%'`

// AllocateUniqueCode picks a suffix (1..999) that avoids active amounts and historical non-top-up amounts.
func AllocateUniqueCode(ctx context.Context, db *sql.DB, baseAmount int64) (int, int64, error) {
	if baseAmount <= 0 || baseAmount > math.MaxInt64-999 {
		return 0, 0, errors.New("base_amount is out of range")
	}
	used := map[int64]bool{}
	if db != nil {
		rows, err := db.QueryContext(ctx, `
			SELECT amount FROM qris_transactions
			WHERE amount BETWEEN ? AND ?
			  AND ((status = 'PENDING' AND expires_at >= NOW()) OR (`+NonTopupPredicate+`))
		`, baseAmount+1, baseAmount+999)
		if err != nil {
			return 0, 0, err
		}
		defer rows.Close()
		for rows.Next() {
			var amt int64
			if rows.Scan(&amt) == nil {
				used[amt] = true
			}
		}
		if err := rows.Err(); err != nil {
			return 0, 0, err
		}
	}

	startOffset := 0
	if n, err := rand.Int(rand.Reader, big.NewInt(999)); err == nil {
		startOffset = int(n.Int64())
	}
	return pickNonCollidingCode(baseAmount, used, startOffset)
}

func pickNonCollidingCode(baseAmount int64, activePending map[int64]bool, startOffset int) (int, int64, error) {
	if baseAmount <= 0 {
		return 0, 0, errors.New("base_amount must be greater than zero")
	}
	for i := 0; i < 999; i++ {
		code := ((startOffset + i) % 999) + 1
		payable := baseAmount + int64(code)
		if !activePending[payable] {
			return code, payable, nil
		}
	}
	return 0, 0, errors.New("all 999 unique QRIS codes are currently busy for this base amount")
}
