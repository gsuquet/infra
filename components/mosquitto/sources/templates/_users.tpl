{{- define "mosquitto.users" -}}
{{- $users := list -}}
{{- range $tenant, $spec := .Values.gitops.tenants -}}
{{- range $spec.projects -}}
{{- if .mqtt -}}
{{- $users = append $users (dict "name" (printf "%s-%s" $tenant .name) "topics" .mqtt.topics) -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- toYaml (dict "users" $users) -}}
{{- end -}}
