{{/*
PostgreSQL name helpers
*/}}
{{- define "pam-charts.postgres.name" -}}
{{- printf "%s-postgres" (include "pam-charts.fullname" .) | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "pam-charts.postgres.labels" -}}
app.kubernetes.io/name: postgres
app.kubernetes.io/component: database
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}