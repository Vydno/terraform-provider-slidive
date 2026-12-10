terraform {
  required_providers {
    slidive = {
      source = "alex011274/slidive"
    }
    local = {
      source = "hashicorp/local"
    }
  }
}

# The catalog is optional: the built-in one knows AWS, Azure, GCP, Cloudflare
# and Kubernetes. Extra entries add your own types or override built-in fields.
provider "slidive" {
  catalog = jsonencode([
    { match = ["type:acme_worker"], service = "Worker", kind = "service" },
  ])
}

data "slidive_component" "web" {
  id    = "web"
  title = "Web"
  type  = "aws_ecs_service"
}

data "slidive_component" "jobs" {
  id    = "jobs"
  title = "Jobs"
  type  = "acme_worker"
}

data "slidive_component" "db" {
  id  = "db"
  ref = "arn:aws:rds:eu-central-1:111122223333:db:shop" # e.g. aws_db_instance.shop.arn
}

data "slidive_relation" "web_db" {
  from  = data.slidive_component.web.id
  to    = data.slidive_component.db.id
  label = "SQL"
}

data "slidive_relation" "jobs_db" {
  from = data.slidive_component.jobs.id
  to   = data.slidive_component.db.id
}

data "slidive_layout" "platform" {
  id    = "platform"
  title = "Shop platform"
  components = [
    data.slidive_component.web.spec,
    data.slidive_component.jobs.spec,
    data.slidive_component.db.spec,
  ]
  relations = [
    data.slidive_relation.web_db.spec,
    data.slidive_relation.jobs_db.spec,
  ]
}

# The bundle returns the static site as a map of file path => content.
data "slidive_bundle" "site" {
  root = data.slidive_layout.platform.spec
}

# Write it to disk (or upload it with aws_s3_object and the same for_each).
resource "local_file" "site" {
  for_each = data.slidive_bundle.site.files
  filename = "${path.module}/site/${each.key}"
  content  = each.value
}
