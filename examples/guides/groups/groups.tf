data "slidive_group" "public" {
  id         = "public"
  title      = "10.20.0.0/24"
  type       = "aws_subnet"
  exposure   = "public"
  components = [data.slidive_component.alb.spec]
}

data "slidive_group" "app" {
  id         = "app"
  title      = "10.20.10.0/24"
  type       = "aws_subnet"
  exposure   = "private"
  components = [data.slidive_component.api.spec]
}

data "slidive_group" "vpc" {
  id       = "vpc"
  title    = "10.20.0.0/16"
  ref      = "arn:aws:ec2:eu-central-1:111122223333:vpc/vpc-0a1b2c3d4e5f60718" # e.g. aws_vpc.main.arn
  groups   = [data.slidive_group.public.spec, data.slidive_group.app.spec]
  boundary = [data.slidive_component.igw.spec] # drawn on the VPC frame
}
