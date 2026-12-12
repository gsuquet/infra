{{- define "promotion.stageName" -}}
{{- printf "%s--%s" .cluster .component -}}
{{- end -}}

{{- define "promotion.kargoExpression" -}}
{{- printf "${{ %s }}" . -}}
{{- end -}}

{{- define "promotion.repoURL" -}}
{{- printf "https://github.com/%s.git" . -}}
{{- end -}}

{{- define "promotion.commitsURL" -}}
{{- printf "https://api.github.com/repos/%s/commits" . -}}
{{- end -}}

{{- define "promotion.latestDeployedStatusIsNotFailure" -}}
{{- $latest := printf "find(response.body, .context == '%s' && .creator?.login == '%s')" .context .creator -}}
{{- printf "response.status == 200 && (len(response.body) < %d || %s != nil) && %s?.state != 'failure'" (int .pageSize) $latest $latest -}}
{{- end -}}
