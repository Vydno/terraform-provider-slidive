data "slidive_component" "orders_api" {
  id    = "orders-api"
  title = "Orders API"
  type  = "aws_ecs_service"
  meta  = { cpu = "512", desired_count = "3" }

  sources = [
    {
      kind = "live"
      ref  = "aws ecs describe-services --cluster shop --services orders-api"
      note = "desired count, task definition"
    },
    { kind = "code", ref = "orders-api:src/routes.py:40", note = "routing rules" },
    { kind = "iac", ref = "terraform-aws-shop@2.3.0:ecs.tf:12", note = "CPU, memory, env vars" },
  ]
}
