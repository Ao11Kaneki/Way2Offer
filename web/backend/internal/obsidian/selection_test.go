package obsidian

import (
	"archive/zip"
	"bytes"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"way2offer-web/internal/storage"
)

func TestSelectedVaultFolders(t *testing.T) {
	store, err := storage.New(t.TempDir(), "")
	if err != nil {
		t.Fatal(err)
	}
	sel := Selection{ProjectsDir: true}
	data, _, err := ExportSelectedZIP(store, sel)
	if err != nil {
		t.Fatal(err)
	}
	z, err := zip.NewReader(bytes.NewReader(data), int64(len(data)))
	if err != nil {
		t.Fatal(err)
	}
	if len(z.File) == 0 {
		t.Fatal("empty export")
	}
	for _, f := range z.File {
		if !strings.HasPrefix(f.Name, RootName+"/"+ProjectsDir+"/") {
			t.Fatal(f.Name)
		}
	}
	vault := t.TempDir()
	initial, err := SyncToDir(store, vault)
	if err != nil {
		t.Fatal(err)
	}
	result, err := SyncSelected(store, vault, sel)
	if err != nil {
		t.Fatal(err)
	}
	if result.PrunedFiles != 0 || result.TotalFiles >= initial.TotalFiles {
		t.Fatal(result)
	}
	if _, err = os.Stat(filepath.Join(initial.TargetDir, AllBankDir, "_目录.md")); err != nil {
		t.Fatal(err)
	}
	manifest, err := os.ReadFile(filepath.Join(initial.TargetDir, ManifestFileName))
	if err != nil || !bytes.Contains(manifest, []byte(AllBankDir+"/_目录.md")) {
		t.Fatal("unselected folder lost from manifest", err)
	}
}
