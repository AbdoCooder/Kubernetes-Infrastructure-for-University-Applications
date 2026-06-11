{{- define "library.name" -}}
{{- .Chart.Name }}
{{- end }}

{{- define "library.labels" -}}
helm.sh/chart: {{ .Chart.Name }}-{{ .Chart.Version | replace "+" "_" }}
app.kubernetes.io/name: {{ include "library.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{- define "library.selectorLabels" -}}
app.kubernetes.io/name: {{ include "library.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{- define "library.configName" -}}
{{ .Release.Name }}-config
{{- end }}

{{- define "library.secretName" -}}
{{ .Release.Name }}-secret
{{- end }}

{{- define "library.dbHost" -}}
{{ .Release.Name }}-db-svc
{{- end }}
