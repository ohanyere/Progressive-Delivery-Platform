{{- define "progressive-demo-api.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "progressive-demo-api.fullname" -}}
{{- if .Values.fullnameOverride }}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- $name := default .Chart.Name .Values.nameOverride }}
{{- if contains $name .Release.Name }}
{{- .Release.Name | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}
{{- end }}

{{- define "progressive-demo-api.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "progressive-demo-api.selectorLabels" -}}
app.kubernetes.io/name: {{ include "progressive-demo-api.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{- define "progressive-demo-api.labels" -}}
helm.sh/chart: {{ include "progressive-demo-api.chart" . }}
{{ include "progressive-demo-api.selectorLabels" . }}
app.kubernetes.io/version: {{ .Values.application.version | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{- define "progressive-demo-api.image" -}}
{{- if .Values.image.digest -}}
{{- printf "%s@%s" .Values.image.repository .Values.image.digest -}}
{{- else -}}
{{- printf "%s:%s" .Values.image.repository .Values.image.tag -}}
{{- end -}}
{{- end }}

{{- define "progressive-demo-api.analysisStep" -}}
analysis:
  templates:
    - templateName: {{ .Values.rollout.canary.profile }}
      clusterScope: true
  args:
    - name: namespace
      valueFrom:
        fieldRef:
          fieldPath: metadata.namespace
    - name: application-name
      valueFrom:
        fieldRef:
          fieldPath: metadata.labels['app.kubernetes.io/name']
    - name: canary-hash
      valueFrom:
        podTemplateHashValue: Latest
{{- end -}}
