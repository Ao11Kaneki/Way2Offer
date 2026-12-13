package httpapi

import (
	"embed"
	"io/fs"
)

//go:embed all:dist
var embeddedFrontend embed.FS

func frontendFS() (fs.FS, error) {
	return fs.Sub(embeddedFrontend, "dist")
}
