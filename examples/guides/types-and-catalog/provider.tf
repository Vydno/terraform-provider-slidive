provider "slidive" {
  catalog = file("${path.module}/catalog.json") # or jsonencode([...])
}
