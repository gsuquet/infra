variable "name" {
  description = "Name of the repository"
  type        = string
  nullable    = false
}

variable "description" {
  description = "One or two sentences shown at the top of the repository"
  type        = string
  nullable    = false
}

variable "private" {
  description = "Hide the repository from everyone but its collaborators. GitHub then needs a paid plan for the rulesets, the environments and auto-merge, and offers no secret scanning outside an organization"
  type        = bool
  default     = false
  nullable    = false
}

variable "topics" {
  description = "Topics of the repository"
  type        = set(string)
  default     = []
  nullable    = false
}

variable "merge_methods" {
  description = "Ways to merge a pull request: squash, rebase or merge"
  type        = list(string)
  default     = ["squash"]
  nullable    = false

  validation {
    condition     = length(var.merge_methods) > 0 && alltrue([for method in var.merge_methods : contains(["squash", "rebase", "merge"], method)])
    error_message = "Name at least one of squash, rebase and merge."
  }
}

variable "auto_merge" {
  description = "Let a pull request merge itself once its required checks pass"
  type        = bool
  default     = false
  nullable    = false
}

variable "squash_keeps_title_only" {
  description = "Make the squashed commit from the title of the pull request alone, without the messages of its commits"
  type        = bool
  default     = false
  nullable    = false
}

variable "suggest_branch_updates" {
  description = "Suggest to update the branch of a pull request that is behind main"
  type        = bool
  default     = false
  nullable    = false
}

variable "web_commit_signoff" {
  description = "Require a sign-off on commits made in the browser"
  type        = bool
  default     = false
  nullable    = false
}

variable "required_checks" {
  description = "Jobs of GitHub Actions that must pass before a merge to main"
  type        = set(string)
  default     = []
  nullable    = false
}

variable "checks_need_newest_main" {
  description = "Require that the checks ran on top of the newest main"
  type        = bool
  default     = false
  nullable    = false
}

variable "immutable_tags" {
  description = "Patterns of the tags that nobody can move or delete once they are pushed"
  type        = list(string)
  default     = []
  nullable    = false
}

variable "generated_branches" {
  description = "Branches that a job writes, without a pull request or a signature, and that nobody can rewrite or delete"
  type        = list(string)
  default     = []
  nullable    = false
}

variable "environments" {
  description = "Environments that only jobs on main can use, with the values of their secrets, keyed by name"
  type        = map(map(string))
  default     = {}
  nullable    = false
}
