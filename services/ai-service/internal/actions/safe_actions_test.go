package actions

import (
	"context"
	"testing"
)

func TestIntentDetectorsAndMarkerStripping(t *testing.T) {
	if !WantsSupportEscalation("Tolong buat tiket keluhan ke admin ya") {
		t.Fatal("expected escalation intent to be detected")
	}
	if WantsSupportEscalation("Rekomendasi makanan enak di Bukit Indah") {
		t.Fatal("did not expect food recommendation to trigger escalation")
	}
	if !WantsOrderCancel("Tolong batalkan pesanan ORD-ABC123 sekarang") {
		t.Fatal("expected cancel order intent to be detected")
	}
	if WantsOrderCancel("Status pesanan saya sekarang apa?") {
		t.Fatal("did not expect status inquiry to trigger cancel")
	}

	cleaned, recs := EvaluateAndExecute(context.Background(), nil, "", "sess-1", "CUSTOMER", "Halo", "Baik, saya bantu. [ACTION:CREATE_TICKET] [ACTION:CANCEL_ORDER]")
	if cleaned != "Baik, saya bantu." {
		t.Fatalf("unexpected cleaned reply: %q", cleaned)
	}
	if len(recs) != 0 {
		t.Fatalf("expected 0 records when db is nil, got %d", len(recs))
	}
}
