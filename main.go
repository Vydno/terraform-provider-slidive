package main

import (
	"context"
	"flag"
	"log"

	"github.com/example/terraform-provider-diagram/internal/provider"
	"github.com/hashicorp/terraform-plugin-framework/providerserver"
)

var version = "0.1.0-dev"

func main() {
	var debug bool
	flag.BoolVar(&debug, "debug", false, "run the provider with support for debuggers like delve")
	flag.Parse()

	err := providerserver.Serve(context.Background(), provider.New(version), providerserver.ServeOpts{
		Address: "registry.terraform.io/proto/diagram",
		Debug:   debug,
	})
	if err != nil {
		log.Fatal(err)
	}
}
