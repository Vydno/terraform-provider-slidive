# A block identified by a real resource: kind, cloud, service, title and meta
# (region, account, ...) are derived from the ARN or id.
data "slidive_component" "orders_db" {
  id          = "orders-db"
  ref         = "arn:aws:rds:eu-central-1:111122223333:db:orders" # e.g. aws_db_instance.orders.arn
  description = "PostgreSQL, Multi-AZ."
  meta        = { engine = "postgres 16" }
  style       = data.slidive_style.critical.spec
  x           = 1
  y           = 0

  # Where a reader (or an agent updating the diagram) can check these facts.
  sources = [
    { kind = "live", ref = "aws rds describe-db-instances --db-instance-identifier orders", note = "engine, instance class" },
    { kind = "iac", ref = "infra@1.4.0:rds.tf:12" },
  ]
}

# Without a cloud id, set type (a Terraform resource type or a catalog type).
# detail makes the block clickable: the camera zooms into the next slide.
data "slidive_component" "orders_api" {
  id     = "orders-api"
  title  = "Orders API"
  type   = "aws_ecs_service"
  x      = 0
  y      = 0
  detail = data.slidive_layout.orders_api.spec
}

# link points at a slide, or a block on it, elsewhere in the same diagram.
data "slidive_component" "db_link" {
  id    = "db"
  title = "orders-db"
  type  = "aws_db_instance"
  link  = { layout = "platform", component = "orders-db" }
}
