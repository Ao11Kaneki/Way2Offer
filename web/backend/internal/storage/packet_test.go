package storage

import (
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"way2offer-web/internal/domain/library"
)

func TestDesktopPacket(t *testing.T) {
	if err := exec.Command("python3", "-I", "-c", "import fcntl").Run(); err != nil {
		t.Skip("requires POSIX Python")
	}
	s, err := New(t.TempDir(), "")
	if err != nil {
		t.Fatal(err)
	}
	ws, err := s.AgentWorkspace(false)
	if err != nil || len(ws.Skills) < 3 {
		t.Fatal(err, len(ws.Skills))
	}
	path := filepath.Join(ws.Root, "tools/library.py")
	if err = os.WriteFile(path, []byte("raise SystemExit(1)"), 0600); err != nil {
		t.Fatal(err)
	}
	ws, err = s.AgentWorkspace(false)
	if err != nil || !ws.Outdated {
		t.Fatal("local changes", err)
	}
	raw, err := os.ReadFile("testdata/personal.json")
	if err != nil {
		t.Fatal(err)
	}
	req := PacketRequest{Action: "preview", Packet: string(raw), Personal: true, ProjectIDs: []string{"demo-orderflow"}}
	preview, err := s.RunPacket(t.Context(), req)
	if err != nil {
		t.Fatal(err)
	}
	req.Action = "commit"
	req.PreviewToken = preview.PreviewToken
	req.Packet += " "
	if _, err = s.RunPacket(t.Context(), req); err == nil {
		t.Fatal("stale token")
	}
	req.Packet = string(raw)
	if _, err = s.RunPacket(t.Context(), req); err != nil {
		t.Fatal(err)
	}
	if _, err = s.MutateBank(func(library.Record) error { return nil }); err == nil {
		t.Fatal("pending edit")
	}
	if _, err = s.RunPacket(t.Context(), PacketRequest{Action: "finalize"}); err != nil {
		t.Fatal(err)
	}
	ws, err = s.AgentWorkspace(true)
	if err != nil || ws.Pending || ws.Outdated {
		t.Fatal("finalize/update", err)
	}
	files, _ := filepath.Glob(filepath.Join(s.BackupsDir(), "agent-*", "tools/library.py"))
	if len(files) != 1 {
		t.Fatal("missing rule backup")
	}
	bank, err := os.ReadFile(filepath.Join(ws.Root, "data/bank.json"))
	if err != nil || !strings.Contains(string(bank), "personal_seen_in") || !strings.Contains(string(bank), "测试场次") {
		t.Fatal("missing personal data", err)
	}
}
