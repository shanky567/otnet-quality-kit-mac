---
name: terraform-change
description: Make safe Terraform changes for Azure infrastructure. Use when adding or changing .tf files, modules, variables, outputs or providers.
---

# Terraform change

1. Every variable has `type`, `description`, and a `validation` block where wrong input is possible.
2. Pin `required_version` and every provider in `required_providers`; commit `.terraform.lock.hcl`.
3. Secrets never in `.tf` or `.tfvars`: read them from Key Vault data sources; mark secret outputs `sensitive = true`.
4. `snake_case` names; tag every taggable resource with `environment`, `owner`, `cost_center`.
5. Reuse modules under `modules/` for repeated infrastructure; one folder per environment.
6. Stateful resources (databases, storage) get `lifecycle { prevent_destroy = true }`.
7. Run `terraform fmt -recursive` and `terraform validate`.
8. Never run `terraform apply` locally against shared environments. The pipeline publishes a plan;
   a human approves it on the `production` environment.
9. When reviewing a plan, call out every resource that will be **destroyed or replaced**.
10. Update the module README for changed variables/outputs (see the update-docs skill).
