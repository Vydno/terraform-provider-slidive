package main

import (
	"context"
	"flag"
	"log"

	"github.com/hashicorp/terraform-plugin-framework/providerserver"
	"github.com/slidive/terraform-provider-slidive/internal/provider"
)

var version = "0.1.0-dev"

func main() {
	var debug bool
	flag.BoolVar(&debug, "debug", false, "run the provider with support for debuggers like delve")
	flag.Parse()

	err := providerserver.Serve(context.Background(), provider.New(version), providerserver.ServeOpts{
		Address: "registry.terraform.io/slidive/slidive",
		Debug:   debug,
	})
	if err != nil {
		log.Fatal(err)
	}
}
