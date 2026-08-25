# OpenTelemetry Collector

The pinned official chart is installed twice: `agent-values.yaml` as a node log-collection DaemonSet and `gateway-values.yaml` as the internal OTLP gateway Deployment. Both explicitly run Collector Contrib 0.159.0. No OpenTelemetry Operator or Collector CRD is used.
