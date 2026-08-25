package features

import (
	"context"

	"github.com/open-feature/go-sdk/openfeature"
)

const (
	DemoResponseV2         = "demo-response-v2"
	DemoEnhancementEnabled = "demo-enhancement-enabled"
)

type Evaluation struct {
	Enabled bool
	Variant string
	Reason  string
}

type Evaluator interface {
	DemoResponse(context.Context, string) Evaluation
	Enhancement(context.Context, string) Evaluation
}

type Recorder interface {
	RecordFeatureEvaluation(flag, variant, reason string)
}

type Service struct {
	client   *openfeature.Client
	recorder Recorder
}

func New(client *openfeature.Client, recorder Recorder) *Service {
	return &Service{client: client, recorder: recorder}
}

func (s *Service) DemoResponse(ctx context.Context, targetingKey string) Evaluation {
	return s.boolean(ctx, DemoResponseV2, false, targetingKey)
}

func (s *Service) Enhancement(ctx context.Context, targetingKey string) Evaluation {
	return s.boolean(ctx, DemoEnhancementEnabled, false, targetingKey)
}

func (s *Service) boolean(ctx context.Context, key string, safeDefault bool, targetingKey string) Evaluation {
	details, err := s.client.BooleanValueDetails(ctx, key, safeDefault, openfeature.NewEvaluationContext(targetingKey, nil))
	result := Evaluation{Enabled: details.Value, Variant: details.Variant, Reason: string(details.Reason)}
	if err != nil {
		result.Enabled = safeDefault
		result.Variant = "default"
		result.Reason = "ERROR"
	}
	if result.Variant == "" {
		result.Variant = "default"
	}
	if result.Reason == "" {
		result.Reason = "UNKNOWN"
	}
	s.recorder.RecordFeatureEvaluation(key, result.Variant, result.Reason)
	return result
}

type Static struct{ ResponseV2, EnhancementOn bool }

func (s Static) DemoResponse(context.Context, string) Evaluation {
	return Evaluation{Enabled: s.ResponseV2, Variant: variant(s.ResponseV2), Reason: "STATIC"}
}
func (s Static) Enhancement(context.Context, string) Evaluation {
	return Evaluation{Enabled: s.EnhancementOn, Variant: variant(s.EnhancementOn), Reason: "STATIC"}
}
func variant(value bool) string {
	if value {
		return "on"
	}
	return "off"
}
