{{- define "cloudflared.secretsStore" -}}
---
apiVersion: v1
kind: ServiceAccount
metadata:
  name: secrets-store
  namespace: {{ .namespace }}
automountServiceAccountToken: false
---
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata:
  name: read-{{ .namespace }}
  namespace: {{ .secretsNamespace }}
rules:
  - apiGroups:
      - ""
    resources:
      - secrets
    resourceNames:
      {{- toYaml .secrets | nindent 6 }}
    verbs:
      - get
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata:
  name: read-{{ .namespace }}
  namespace: {{ .secretsNamespace }}
roleRef:
  apiGroup: rbac.authorization.k8s.io
  kind: Role
  name: read-{{ .namespace }}
subjects:
  - kind: ServiceAccount
    name: secrets-store
    namespace: {{ .namespace }}
---
apiVersion: external-secrets.io/v1
kind: SecretStore
metadata:
  name: secrets
  namespace: {{ .namespace }}
  annotations:
    argocd.argoproj.io/sync-options: SkipDryRunOnMissingResource=true
spec:
  provider:
    kubernetes:
      remoteNamespace: {{ .secretsNamespace }}
      server:
        url: https://kubernetes.default.svc
        caProvider:
          type: ConfigMap
          name: kube-root-ca.crt
          key: ca.crt
      auth:
        serviceAccount:
          name: secrets-store
{{- end }}
