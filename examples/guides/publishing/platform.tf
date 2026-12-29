# Not part of the docs: a block whose ref is only known after apply, as with a
# real resource that does not exist yet.
resource "terraform_data" "db" {
  input = "arn:aws:rds:eu-central-1:111122223333:db:orders"
}

data "slidive_component" "db" {
  id  = "orders-db"
  ref = terraform_data.db.output
}

data "slidive_layout" "platform" {
  id         = "platform"
  title      = "Shop platform"
  components = [data.slidive_component.db.spec]
}
