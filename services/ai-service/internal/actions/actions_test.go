package actions

import (
	"context"
	"testing"
)

func TestExecuteSafeActionsStripsDirectivesAndRejectsDisallowedCommands(t *testing.T) {
	reply := "Permintaan diproses. [ACTION:APPROVE_WITHDRAW|amount=500000] Silakan tunggu."
	cleaned, exec := ExecuteSafeActions(context.Background(), nil, "u1", "CUSTOMER", "tolong cairkan", reply, nil)

	if cleaned != "Permintaan diproses.  Silakan tunggu." && cleaned != "Permintaan diproses. Silakan tunggu." {
		t.Fatalf("expected directive stripped from reply, got %q", cleaned)
	}
	if len(exec) != 1 || exec[0].Status != "rejected" {
		t.Fatalf("expected disallowed action to be rejected, got %+v", exec)
	}
}

func TestExecuteSafeActionsRejectsCancelWithoutDBOrUser(t *testing.T) {
	cleaned, exec := ExecuteSafeActions(
		context.Background(),
		nil,
		"",
		"CUSTOMER",
		"batalkan order ORD-1",
		"Baik, saya cek.[ACTION:CANCEL_ORDER|order=ORD-1]",
		nil,
	)
	if cleaned != "Baik, saya cek." {
		t.Fatalf("cleaned = %q, want %q", cleaned, "Baik, saya cek.")
	}
	if len(exec) != 1 || exec[0].Type != "cancel_order" || exec[0].Status != "rejected" {
		t.Fatalf("expected rejected cancel_order, got %+v", exec)
	}
}

func TestParseDirectiveCreateTicket(t *testing.T) {
	act := parseDirective("CREATE_TICKET|subject=Kendala QRIS|order_id=ORD-101", "QRIS sudah bayar")
	if act == nil || act.Type != "create_ticket" || act.Subject != "Kendala QRIS" || act.OrderID != "ORD-101" {
		t.Fatalf("unexpected parsed action: %+v", act)
	}
}

