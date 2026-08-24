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

{{- define "progressive-demo-api.previewServiceName" -}}
{{- printf "%s-preview" (include "progressive-demo-api.fullname" . | trunc 55 | trimSuffix "-") -}}
{{- end }}

{{- define "progressive-demo-api.canaryServiceName" -}}
{{- printf "%s-canary" (include "progressive-demo-api.fullname" . | trunc 56 | trimSuffix "-") -}}
{{- end }}

{{- define "progressive-demo-api.virtualServiceName" -}}
{{- printf "%s-traffic" (include "progressive-demo-api.fullname" . | trunc 55 | trimSuffix "-") -}}
{{- end }}

{{- define "progressive-demo-api.analysis" -}}
templates:
  - templateName: {{ .Values.delivery.profile }}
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
  - name: candidate-hash
    valueFrom:
      podTemplateHashValue: Latest
{{- end -}}

{{- define "progressive-demo-api.serviceSpec" -}}
type: {{ .Values.service.type }}
selector:
  {{- include "progressive-demo-api.selectorLabels" . | nindent 2 }}
ports:
  - name: http
    port: {{ .Values.service.port }}
    targetPort: http
    protocol: TCP
{{- end -}}
