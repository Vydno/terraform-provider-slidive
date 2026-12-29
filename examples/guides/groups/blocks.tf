data "slidive_component" "igw" {
  id    = "igw"
  title = "Internet gateway"
  type  = "aws_internet_gateway"
  x     = 0
  y     = 0
}

data "slidive_component" "alb" {
  id    = "alb"
  title = "Load balancer"
  type  = "aws_lb"
  x     = 1
  y     = 0
}

data "slidive_component" "api" {
  id    = "orders-api"
  title = "Orders API"
  type  = "aws_ecs_service"
  x     = 2
  y     = 0
}

data "slidive_component" "ci" {
  id    = "ci"
  title = "CI/CD"
  kind  = "external"
  x     = 1
  y     = 2
}
