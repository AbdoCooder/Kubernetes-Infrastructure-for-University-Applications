{{/*
Expand the name of the chart.
*/}}
{{- define "student-portal.name" -}}
{{- .Chart.Name }}
{{- end }}

{{/*
Common labels – applied to every resource.
*/}}
{{- define "student-portal.labels" -}}
helm.sh/chart: {{ .Chart.Name }}-{{ .Chart.Version | replace "+" "_" }}
app.kubernetes.io/name: {{ include "student-portal.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Selector labels – used in matchLabels (immutable after first deploy).
*/}}
{{- define "student-portal.selectorLabels" -}}
app.kubernetes.io/name: {{ include "student-portal.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
ConfigMap name
*/}}
{{- define "student-portal.configName" -}}
{{ .Release.Name }}-config
{{- end }}

{{/*
Secret name
*/}}
{{- define "student-portal.secretName" -}}
{{ .Release.Name }}-secret
{{- end }}

{{/*
Database service hostname (used in ConfigMap DB_HOST)
*/}}
{{- define "student-portal.dbHost" -}}
{{ .Release.Name }}-db-svc
{{- end }}
