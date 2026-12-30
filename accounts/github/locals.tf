locals {
  common_checks = ["changes", "json-toml", "lock", "renovate", "secrets", "shell", "title", "typos", "workflows", "yaml"]

  repositories = {
    "atrium" = {
      description             = "Start, run and change your projects from one place. An internal developer platform that writes to Git and never holds a key to your clusters."
      topics                  = ["cloudflare-workers", "developer-portal", "gitops", "golang", "hexagonal-architecture", "hono", "internal-developer-platform", "kubernetes", "platform-engineering", "solidjs", "typescript"]
      auto_merge              = true
      squash_keeps_title_only = true
      suggest_branch_updates  = true
      web_commit_signoff      = true
      checks                  = ["code", "packages", "website"]
      environments            = ["production"]
    }

    "gitops-platform" = {
      description = "The exact manifests each cluster runs, one folder per component, rendered from gsuquet/infra and proven by CI. Argo CD follows main, so a merge is a deployment."
      topics      = ["argocd", "continuous-deployment", "gitops", "helm", "internal-developer-platform", "kubernetes", "kubernetes-manifests", "platform-engineering", "rendered-manifests"]
      auto_merge  = true
      checks      = ["provenance"]
    }

    "gitops-tenants" = {
      description             = "The projects and applications that run on the platform, declared by the tenants who own them. Argo CD follows main, so a merge is a deployment."
      topics                  = ["argocd", "continuous-deployment", "gitops", "internal-developer-platform", "kubernetes", "kubernetes-manifests", "multi-tenancy", "platform-engineering"]
      auto_merge              = true
      checks                  = []
      checks_need_newest_main = true
      environments            = ["cloudflare"]
    }

    "helm-charts" = {
      description    = "Shared Helm charts to deploy an application on Kubernetes without writing its manifests by hand. Each chart has its own version and is published as an OCI artifact."
      topics         = ["ghcr", "helm", "helm-charts", "internal-developer-platform", "kubernetes", "oci", "platform-engineering"]
      checks         = ["charts"]
      immutable_tags = ["*-*.*.*"]
    }

    "infra" = {
      description             = "Create Kubernetes clusters with Terraform and declare what runs on each one. The clusters, the Cloudflare account and the catalog of components of an internal developer platform."
      topics                  = ["argocd", "cloudflare", "gitops", "helm", "homelab", "infrastructure-as-code", "internal-developer-platform", "kind", "kubernetes", "platform-engineering", "talos", "terraform"]
      merge_methods           = ["squash", "rebase"]
      squash_keeps_title_only = true
      suggest_branch_updates  = true
      web_commit_signoff      = true
      checks                  = ["gitops", "manifests-diff", "terraform"]
    }
  }
}
