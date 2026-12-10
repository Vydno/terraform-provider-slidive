# A frame around components. With groups, every component of the slide needs
# x/y; the frame is sized from its members.
data "slidive_group" "vpc" {
  id         = "vpc"
  ref        = "arn:aws:ec2:eu-central-1:111122223333:vpc/vpc-0a1b2c3d4e5f60718" # e.g. aws_vpc.main.arn
  title      = "VPC"
  exposure   = "private"
  components = [data.slidive_component.orders_api.spec, data.slidive_component.orders_db.spec]
}
