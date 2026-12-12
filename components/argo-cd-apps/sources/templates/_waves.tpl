{{- define "argo-cd-apps.waveAfterTheComponents" -}}
{{- $highestComponentWave := 1 }}
{{- range .Values.gitops.cluster.components }}
{{- $highestComponentWave = max $highestComponentWave (int .syncWave) }}
{{- end }}
{{- add1 $highestComponentWave }}
{{- end }}
