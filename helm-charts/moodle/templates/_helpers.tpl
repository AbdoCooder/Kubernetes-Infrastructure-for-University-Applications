{{- define "moodle.name" -}}
{{- .Chart.Name }}
{{- end }}

{{- define "moodle.labels" -}}
helm.sh/chart: {{ .Chart.Name }}-{{ .Chart.Version | replace "+" "_" }}
app.kubernetes.io/name: {{ include "moodle.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{- define "moodle.selectorLabels" -}}
app.kubernetes.io/name: {{ include "moodle.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{- define "moodle.configName" -}}
{{ .Release.Name }}-config
{{- end }}

{{- define "moodle.secretName" -}}
{{ .Release.Name }}-secret
{{- end }}

{{- define "moodle.dbHost" -}}
{{- if .Values.config.dbHost }}
{{- .Values.config.dbHost }}
{{- else }}
{{ .Release.Name }}-db-svc
{{- end }}
{{- end }}
