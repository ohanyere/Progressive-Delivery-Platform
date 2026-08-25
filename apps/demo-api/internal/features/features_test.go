package features

import (
	"context"
	"testing"

	"github.com/open-feature/go-sdk/openfeature"
)

type recorder struct{ count int }

func (r *recorder) RecordFeatureEvaluation(_, _, _ string) { r.count++ }

func TestNoProviderUsesSafeDefaults(t *testing.T) {
	openfeature.Shutdown()
	record := &recorder{}
	service := New(openfeature.NewDefaultClient(), record)
	if service.DemoResponse(context.Background(), "subject").Enabled {
		t.Fatal("v2 enabled without provider")
	}
	if service.Enhancement(context.Background(), "subject").Enabled {
		t.Fatal("enhancement enabled without provider")
	}
	if record.count != 2 {
		t.Fatalf("recorded evaluations = %d", record.count)
	}
}
