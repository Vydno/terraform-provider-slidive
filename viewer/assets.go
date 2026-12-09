// Package viewer holds the static viewer that is embedded into the provider
// binary, so the generated site is pinned to the provider version.
package viewer

import "embed"

//go:embed index.html viewer.js viewer.css
var Assets embed.FS
