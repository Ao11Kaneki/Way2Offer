package syncipc

import (
	"bytes"
	"encoding/json"

	"way2offer-web/internal/syncproto"
)

func handleCanonicalizeWorkspace(req Request) Response {
	var p struct {
		WorkspaceJSON string `json:"workspaceJson"`
	}
	if err := json.Unmarshal(req.Payload, &p); err != nil {
		return errResp(req.ID, "INVALID_PAYLOAD", err.Error())
	}
	_, canonBytes, sha, err := syncproto.CanonicalizeWorkspace([]byte(p.WorkspaceJSON))
	if err != nil {
		return classifyErr(req.ID, err)
	}
	return okResp(req.ID, map[string]any{
		"canonicalJson": string(canonBytes),
		"sha256":        sha,
	})
}

func handleApplyWorkspace(req Request) Response {
	var p struct {
		CanonicalJSON      string `json:"canonicalJson"`
		LocalWorkspaceJSON string `json:"localWorkspaceJson"`
		ForSwift           bool   `json:"forSwift"`
	}
	if err := json.Unmarshal(req.Payload, &p); err != nil {
		return errResp(req.ID, "INVALID_PAYLOAD", err.Error())
	}
	dec := json.NewDecoder(bytes.NewReader([]byte(p.CanonicalJSON)))
	dec.UseNumber()
	var canon map[string]any
	if err := dec.Decode(&canon); err != nil {
		return errResp(req.ID, "INVALID_PAYLOAD", err.Error())
	}
	out, err := syncproto.ApplyCanonicalWorkspace(canon, []byte(p.LocalWorkspaceJSON), p.ForSwift)
	if err != nil {
		return classifyErr(req.ID, err)
	}
	return okResp(req.ID, map[string]any{"workspaceJson": string(out)})
}

func handleCanonicalizeQuickNotes(req Request) Response {
	var p struct {
		QuickNotesJSON string `json:"quickNotesJson"`
	}
	if err := json.Unmarshal(req.Payload, &p); err != nil {
		return errResp(req.ID, "INVALID_PAYLOAD", err.Error())
	}
	_, canonBytes, sha, err := syncproto.CanonicalizeQuickNotes([]byte(p.QuickNotesJSON))
	if err != nil {
		return classifyErr(req.ID, err)
	}
	return okResp(req.ID, map[string]any{
		"canonicalJson": string(canonBytes),
		"sha256":        sha,
	})
}

func handleCanonicalizeLibrary(req Request) Response {
	var p struct {
		LibraryDir string `json:"libraryDir"`
	}
	if err := json.Unmarshal(req.Payload, &p); err != nil || p.LibraryDir == "" {
		return errResp(req.ID, "INVALID_PAYLOAD", "libraryDir is required")
	}
	_, canonBytes, sha, err := syncproto.CanonicalizeLibraryDir(p.LibraryDir)
	if err != nil {
		return classifyErr(req.ID, err)
	}
	return okResp(req.ID, map[string]any{
		"canonicalJson": string(canonBytes),
		"sha256":        sha,
	})
}

func handleValidateDocument(req Request) Response {
	var p struct {
		Entity       string `json:"entity"`
		DocumentJSON string `json:"documentJson"`
	}
	if err := json.Unmarshal(req.Payload, &p); err != nil || p.Entity == "" {
		return errResp(req.ID, "INVALID_PAYLOAD", "entity and documentJson are required")
	}
	if err := syncproto.ValidateDocument(p.Entity, []byte(p.DocumentJSON)); err != nil {
		return classifyErr(req.ID, err)
	}
	return okResp(req.ID, map[string]any{"valid": true})
}
