package features

import (
	"context"
	"encoding/json"
	"os"
	"testing"
	"time"

	"github.com/open-feature/go-sdk-contrib/providers/flagd/pkg"
	"github.com/open-feature/go-sdk/openfeature"
)

func TestFlagdIntegration(t *testing.T) {
	if os.Getenv("FLAGD_INTEGRATION") != "1" {
		t.Skip("requires pinned local flagd")
	}
	provider, err := flagd.NewProvider(flagd.FromEnv())
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	if err := openfeature.SetProviderWithContextAndWait(ctx, provider); err != nil {
		t.Fatal(err)
	}
	defer openfeature.Shutdown()
	service := New(openfeature.NewDefaultClient(), &recorder{})
	if service.DemoResponse(ctx, "").Enabled {
		t.Fatal("missing targeting key must use safe off variant")
	}
	on := 0
	for index := 0; index < 100; index++ {
		key := "stable-subject-" + string(rune(index+1000))
		first := service.DemoResponse(ctx, key).Enabled
		second := service.DemoResponse(ctx, key).Enabled
		if first != second {
			t.Fatalf("non-deterministic assignment for %q", key)
		}
		if first {
			on++
		}
	}
	if on == 0 || on > 30 {
		t.Fatalf("unexpected conservative cohort size: %d/100", on)
	}
	if service.Enhancement(ctx, "stable-subject").Enabled {
		t.Fatal("kill switch should be off")
	}
	path := os.Getenv("FLAGD_DEFINITION_PATH")
	content, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	var definition map[string]any
	if err = json.Unmarshal(content, &definition); err != nil {
		t.Fatal(err)
	}
	flag := definition["flags"].(map[string]any)[DemoResponseV2].(map[string]any)
	flag["defaultVariant"] = "on"
	delete(flag, "targeting")
	content, err = json.Marshal(definition)
	if err != nil {
		t.Fatal(err)
	}
	if err = os.WriteFile(path, content, 0o644); err != nil {
		t.Fatal(err)
	}
	deadline := time.Now().Add(5 * time.Second)
	for !service.DemoResponse(ctx, "").Enabled && time.Now().Before(deadline) {
		time.Sleep(100 * time.Millisecond)
	}
	if !service.DemoResponse(ctx, "").Enabled {
		t.Fatal("flagd did not reload the updated file")
	}
}
