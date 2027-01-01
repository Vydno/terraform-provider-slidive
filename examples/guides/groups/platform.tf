data "slidive_relation" "deploy" {
  from  = data.slidive_component.ci.id
  to    = data.slidive_group.vpc.id # the arrow ends at the frame
  label = "deploys"
  kind  = "control"
}

data "slidive_layout" "platform" {
  id         = "platform"
  title      = "Shop platform"
  groups     = [data.slidive_group.vpc.spec] # nested groups come in through their parent
  components = [data.slidive_component.ci.spec]
  relations  = [data.slidive_relation.deploy.spec]
}
