package main

import (
	"context"
	"flag"
	"log"

	"github.com/Vydno/terraform-provider-slidive/internal/provider"
	"github.com/hashicorp/terraform-plugin-framework/providerserver"
)

// version is set by GoReleaser (-X main.version=...) on release builds.
var version = "dev"

func main() {
	var debug bool
	flag.BoolVar(&debug, "debug", false, "run the provider with support for debuggers like delve")
	flag.Parse()

	err := providerserver.Serve(context.Background(), provider.New(version), providerserver.ServeOpts{
		Address: "registry.terraform.io/vydno/slidive",
		Debug:   debug,
	})
	if err != nil {
		log.Fatal(err)
	}
}
