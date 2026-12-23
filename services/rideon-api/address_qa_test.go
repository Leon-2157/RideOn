package main

import (
	"bytes"
	"net/http/httptest"
	"testing"
)

func TestStage2DefaultAddressAtomic(t *testing.T) {
	q := stage2(t)
	user, token := q.user("CUSTOMER")
	add := func() qaResult {
		req := httptest.NewRequest("POST", "/v1/auth/addresses", bytes.NewBufferString(`{"address":"Synthetic","lat":5.1,"lng":97.1}`))
		req.Header.Set("Authorization", "Bearer "+token)
		w := httptest.NewRecorder()
		q.handleAuthAddresses(w, req)
		return qaResult{code: w.Code}
	}
	a, b := raceOrders(add, add)
	if a.code != 201 || b.code != 201 {
		t.Fatalf("concurrent saves: %d %d", a.code, b.code)
	}
	check := func() string {
		var count, defaults int
		var selected string
		err := q.db.QueryRow(`SELECT COUNT(*),SUM(is_default),MAX(IF(is_default,id,'')) FROM user_addresses WHERE user_id=?`, user).Scan(&count, &defaults, &selected)
		if err != nil || count != 2 || defaults != 1 {
			t.Fatal("default address invariant", err, count, defaults)
		}
		return selected
	}
	before := check()

	// Scoped to this fixture on the disposable Stage 2 database only.
	q.exec(`CREATE TRIGGER fail_address_save BEFORE INSERT ON user_addresses FOR EACH ROW BEGIN IF NEW.user_id='` + user + `' THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='fixture'; END IF; END`)
	defer q.exec(`DROP TRIGGER fail_address_save`)
	if add().code != 500 || check() != before {
		t.Fatal("failed save changed the default")
	}
}
