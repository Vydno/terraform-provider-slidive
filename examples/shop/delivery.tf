# ================================================ level 2: CI/CD

data "slidive_component" "delivery_developers" {
  id          = "developers"
  title       = "Developers"
  kind        = "user"
  description = <<-MD
    Push small changes to a branch, several times a day.

    They have no keys for production, so a stolen laptop cannot change the shop.
  MD
  x           = 0
  y           = 0
  sources     = [{ kind = "doc", ref = "https://docs.example.com/shop/delivery/first-day", note = "how to start" }]
}

data "slidive_component" "delivery_reviewer" {
  id          = "reviewer"
  title       = "Reviewer"
  kind        = "user"
  description = <<-MD
    A second person reads every change.

    Changes to payments need two of them.
  MD
  x           = 0
  y           = 1
  sources     = [{ kind = "code", ref = "orders-api:CODEOWNERS:1", note = "who reviews what" }]
}

data "slidive_component" "delivery_repository" {
  id          = "repository"
  title       = "Repository"
  service     = "Git"
  kind        = "external"
  description = <<-MD
    Code, pipeline and migrations of a service in one place.

    What is on `main` is what runs in production, or will in 15 minutes.
  MD
  x           = 1
  y           = 0
  sources     = [{ kind = "code", ref = "orders-api:README.md", note = "start here" }]
}

data "slidive_component" "delivery_checks" {
  id          = "checks"
  title       = "Pull request checks"
  service     = "CI job"
  kind        = "external"
  description = <<-MD
    Tests, lint and a Terraform plan in six minutes.

    Without green checks the merge button stays closed.
  MD
  meta        = { time = "6 min" }
  x           = 1
  y           = 1
  sources     = [{ kind = "deploy", ref = "orders-api:.ci/checks.yml:1", note = "jobs" }]
}

data "slidive_component" "delivery_build" {
  id          = "build"
  title       = "Build"
  service     = "CI job"
  kind        = "external"
  description = <<-MD
    Makes one image, and the same image goes everywhere.

    It is never built again for production, so we run exactly what we tested.
  MD
  x           = 2
  y           = 0
  sources     = [{ kind = "deploy", ref = "orders-api:.ci/pipeline.yml:22", note = "build job" }]
}

data "slidive_component" "delivery_image_scan" {
  id          = "image-scan"
  title       = "Image scan"
  service     = "CI job"
  kind        = "external"
  description = <<-MD
    Stops an image with a known serious hole.

    A hole without a fix can be accepted for 30 days, with a name next to it.
  MD
  x           = 2
  y           = 1
  sources     = [{ kind = "deploy", ref = "orders-api:.ci/pipeline.yml:41", note = "limits" }]
}

data "slidive_component" "delivery_rollback_alarm" {
  id          = "rollback-alarm"
  title       = "Rollback alarm"
  type        = "aws_cloudwatch_metric_alarm"
  kind        = "security"
  service     = "Alarm"
  description = <<-MD
    Watches errors and orders per minute after a release.

    Over 1 % errors, or far fewer orders than usual, and the old version comes back.
  MD
  meta        = { watch = "10 min" }
  x           = 2
  y           = 2
  sources     = [{ kind = "iac", ref = "shop-infra:delivery/alarms.tf:4", note = "limits" }]
}

data "slidive_component" "delivery_registry" {
  id          = "registry"
  title       = "Image registry"
  type        = "aws_ecr_repository"
  kind        = "storage"
  service     = "ECR"
  description = <<-MD
    Keeps the last 50 images of every service.

    Going back means starting an old image, which takes two minutes.
  MD
  x           = 3
  y           = 0
  sources = [
    { kind = "live", ref = "aws ecr describe-images --repository-name orders-api", note = "latest images" },
    { kind = "iac", ref = "shop-infra:delivery/ecr.tf:3", note = "who may pull" },
  ]
}

data "slidive_component" "delivery_rollout" {
  id          = "rollout"
  title       = "Rollout"
  type        = "aws_codedeploy_deployment_group"
  kind        = "service"
  service     = "CodeDeploy"
  description = <<-MD
    Starts new tasks next to the old and moves 10 % first.

    The other 90 % follow after five quiet minutes, so a bad release hurts few people.
  MD
  meta        = { first_step = "10 %", wait = "5 min" }
  style       = data.slidive_style.critical.spec
  x           = 3
  y           = 1
  sources = [
    { kind = "live", ref = "aws deploy list-deployments --application-name shop", note = "latest rollouts" },
    { kind = "iac", ref = "shop-infra:delivery/codedeploy.tf:12", note = "steps" },
  ]
}

data "slidive_component" "delivery_migrate" {
  id          = "migrate"
  title       = "Schema migrations"
  type        = "aws_ecs_task_definition"
  kind        = "function"
  service     = "ECS task"
  description = <<-MD
    Changes the tables before the new code starts.

    If it fails, the rollout stops and the old code goes on working.
  MD
  x           = 3
  y           = 2
  sources = [
    { kind = "code", ref = "orders-api:migrations/README.md", note = "rules for a change" },
    { kind = "iac", ref = "shop-infra:delivery/migrate.tf:2", note = "task" },
  ]
}

data "slidive_component" "delivery_web" {
  id          = "web"
  title       = "Web storefront"
  type        = "aws_ecs_service"
  description = <<-MD
    Released by its own team, without waiting for others.

    Old and new versions run side by side for some minutes, and must agree on the API.
  MD
  link        = { layout = "platform", component = "web" }
  x           = 4
  y           = 0
  sources     = [{ kind = "deploy", ref = "shop-web:.ci/pipeline.yml:50", note = "rollout" }]
}

data "slidive_component" "delivery_orders_api" {
  id          = "orders-api"
  title       = "Orders API"
  type        = "aws_ecs_service"
  description = <<-MD
    The most careful rollout, as every error is a lost sale.

    No releases from Friday noon to Monday, or in sale week.
  MD
  link        = { layout = "platform", component = "orders-api" }
  x           = 4
  y           = 1
  sources     = [{ kind = "deploy", ref = "orders-api:.ci/pipeline.yml:64", note = "rollout" }]
}

data "slidive_component" "delivery_orders_db" {
  id          = "orders-db"
  title       = "Orders DB"
  type        = "aws_db_instance"
  description = <<-MD
    Changed in small steps, never with a long lock.

    A column is removed one release after the last code that used it.
  MD
  link        = { layout = "platform", component = "orders-db" }
  x           = 4
  y           = 2
  sources     = [{ kind = "code", ref = "orders-api:migrations/README.md", note = "rules for a change" }]
}

data "slidive_group" "delivery_code_host" {
  id          = "code-host"
  title       = "Code host"
  kind        = "external"
  description = <<-MD
    A service we rent: source code and build machines.

    When it is down we cannot release, but the shop keeps running.
  MD
  components = [
    data.slidive_component.delivery_repository.spec,
    data.slidive_component.delivery_checks.spec,
    data.slidive_component.delivery_build.spec,
    data.slidive_component.delivery_image_scan.spec,
  ]
  sources = [{ kind = "doc", ref = "https://docs.example.com/shop/partners/code-host", note = "contract and status page" }]
}

data "slidive_group" "delivery_tools_account" {
  id          = "tools-account"
  title       = "shop-tools"
  type        = "aws_organizations_account"
  description = <<-MD
    Holds the keys to production, apart from both sides.

    The build machines can only ask for a release here; they cannot touch production.
  MD
  components = [
    data.slidive_component.delivery_registry.spec,
    data.slidive_component.delivery_rollout.spec,
    data.slidive_component.delivery_migrate.spec,
  ]
  sources = [{ kind = "iac", ref = "shop-infra:accounts/tools.tf:1", note = "account and roles" }]
}

data "slidive_group" "delivery_production" {
  id          = "production"
  title       = "shop-prod"
  ref         = local.ids.account
  description = <<-MD
    What customers use. Changed only from the left.

    The role that changes it lasts one hour and works only for this pipeline.
  MD
  components = [
    data.slidive_component.delivery_web.spec,
    data.slidive_component.delivery_orders_api.spec,
    data.slidive_component.delivery_orders_db.spec,
  ]
  sources = [{ kind = "iac", ref = "shop-infra:accounts/prod.tf:31", note = "deploy role" }]
}

locals {
  delivery_relations = {
    developers_to_repository  = { from = "developers", to = "repository", label = "push", src = "orders-api:CONTRIBUTING.md:5" }
    reviewer_to_repository    = { from = "reviewer", to = "repository", kind = "control", label = "approve", src = "orders-api:CODEOWNERS:1" }
    repository_to_checks      = { from = "repository", to = "checks", kind = "async", label = "pull request", src = "orders-api:.ci/checks.yml:3" }
    repository_to_build       = { from = "repository", to = "build", kind = "async", label = "merge", src = "orders-api:.ci/pipeline.yml:3" }
    build_to_image_scan       = { from = "build", to = "image-scan", kind = "dependency", label = "must pass", src = "orders-api:.ci/pipeline.yml:41" }
    build_to_registry         = { from = "build", to = "registry", kind = "data", label = "push image", src = "orders-api:.ci/pipeline.yml:35" }
    build_to_rollout          = { from = "build", to = "rollout", kind = "control", label = "start", src = "orders-api:.ci/pipeline.yml:64" }
    rollout_to_registry       = { from = "rollout", to = "registry", kind = "dependency", label = "use image", src = "shop-infra:delivery/codedeploy.tf:30" }
    rollout_to_migrate        = { from = "rollout", to = "migrate", kind = "control", label = "run first", src = "orders-api:.ci/pipeline.yml:58" }
    rollback_alarm_to_rollout = { from = "rollback-alarm", to = "rollout", kind = "control", label = "undo", src = "shop-infra:delivery/alarms.tf:19" }
    rollout_to_web            = { from = "rollout", to = "web", kind = "control", label = "replace", src = "shop-web:.ci/pipeline.yml:50" }
    rollout_to_orders_api     = { from = "rollout", to = "orders-api", kind = "control", label = "replace", src = "orders-api:.ci/pipeline.yml:64" }
    migrate_to_orders_db      = { from = "migrate", to = "orders-db", kind = "control", label = "change tables", src = "orders-api:migrations/run.sh:9" }
  }
}

data "slidive_relation" "delivery" {
  for_each = local.delivery_relations
  from     = each.value.from
  to       = each.value.to
  kind     = try(each.value.kind, null)
  label    = each.value.label
  sources  = [{ kind = "code", ref = each.value.src }]
}

data "slidive_layout" "delivery" {
  id          = "delivery"
  title       = "Delivery: from a commit to production"
  description = "About ten releases a day. Small steps, each checked, and the last one can undo itself."
  components = [
    data.slidive_component.delivery_developers.spec,
    data.slidive_component.delivery_reviewer.spec,
    data.slidive_component.delivery_rollback_alarm.spec,
  ]
  groups = [
    data.slidive_group.delivery_code_host.spec,
    data.slidive_group.delivery_tools_account.spec,
    data.slidive_group.delivery_production.spec,
  ]
  relations = values(data.slidive_relation.delivery)[*].spec
  sources = [
    { kind = "deploy", ref = "orders-api:.ci/pipeline.yml:1", note = "stages" },
    { kind = "doc", ref = "https://docs.example.com/shop/delivery", note = "rules for a release" },
  ]
}
