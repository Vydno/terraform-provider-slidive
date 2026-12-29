data "slidive_component" "db" {
  id  = "orders-db"
  ref = "arn:aws:rds:eu-central-1:111122223333:db:orders" # e.g. aws_db_instance.orders.arn
  x   = 1
  y   = 0
}

data "slidive_group" "app" {
  id       = "app"
  exposure = "private"

  # e.g. azurerm_subnet.app.id
  ref = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/shop/providers/Microsoft.Network/virtualNetworks/main/subnets/app"

  components = [data.slidive_component.worker.spec]
}

# Cloudflare and Kubernetes ids are opaque, so give the resource type.
data "slidive_component" "zone" {
  id    = "zone"
  title = "shop.example.com"
  type  = "cloudflare_zone"
  x     = 0
  y     = 0
}
