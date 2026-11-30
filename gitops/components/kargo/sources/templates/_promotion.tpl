{{- define "promotion.stageName" -}}
{{- printf "%s--%s" .cluster .component -}}
{{- end -}}

{{- define "promotion.kargoExpression" -}}
{{- printf "${{ %s }}" . -}}
{{- end -}}

{{- define "promotion.repoURL" -}}
{{- printf "https://github.com/%s.git" . -}}
{{- end -}}

{{- define "promotion.statusesURL" -}}
{{- printf "https://api.github.com/repos/%s/commits/%s/statuses" .repository .branch -}}
{{- end -}}

{{- define "promotion.latestDeployedStatusIs" -}}
{{- printf "response.status == 200 && find(response.body, .context == '%s' && .creator.login == '%s')?.state == '%s'" .context .creator .state -}}
{{- end -}}
