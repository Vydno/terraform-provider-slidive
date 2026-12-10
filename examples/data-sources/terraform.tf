# Not part of the docs: lets `make examples` apply all data source examples
# together as one configuration.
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
