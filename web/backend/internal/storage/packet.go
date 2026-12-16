package storage

import (
	"context"
	"errors"
	"os"
	"os/exec"
	"strings"
	"time"
	"way2offer-web/assets"
)

type PacketRequest struct {
	Action                    string
	Packet                    string
	PreviewToken              string
	Personal                  bool
	ProjectIDs, ExperienceIDs []string
}

type PacketResult struct {
	Message      string `json:"message"`
	PreviewToken string `json:"previewToken,omitempty"`
}

// Run the embedded desktop importer in isolation. Never run code from the writable library.
func (s *Store) RunPacket(ctx context.Context, req PacketRequest) (PacketResult, error) {
	var result PacketResult
	if req.Action != "preview" && req.Action != "commit" && req.Action != "finalize" {
		return result, errors.New("未知导入操作")
	}
	if req.Action == "commit" && len(req.PreviewToken) != 64 {
		return result, errors.New("请重新预览")
	}
	if _, err := s.AgentWorkspace(false); err != nil {
		return result, err
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	script, err := assets.InterviewAgent.ReadFile("interview-agent/tools/library.py")
	if err != nil {
		return result, err
	}
	args := []string{"-I", "-X", "utf8", "-"}
	if req.Action == "finalize" {
		args = append(args, "finalize")
	} else {
		f, err := os.CreateTemp("", "way2offer-*.json")
		if err != nil {
			return result, err
		}
		defer os.Remove(f.Name())
		_, err = f.WriteString(req.Packet)
		closeErr := f.Close()
		if err != nil {
			return result, err
		}
		if closeErr != nil {
			return result, closeErr
		}
		args = append(args, "import", f.Name())
		if req.Personal {
			args = append(args, "--personal")
		}
		for _, id := range req.ProjectIDs {
			args = append(args, "--project-interview="+id)
		}
		for _, id := range req.ExperienceIDs {
			args = append(args, "--experience-interview="+id)
		}
		if req.Action == "preview" {
			args = append(args, "--dry-run")
		} else {
			args = append(args, "--preview-token="+req.PreviewToken)
		}
	}
	// The importer derives ROOT from __file__. Supply its normal library-relative name.
	ctx, cancel := context.WithTimeout(ctx, 60*time.Second)
	defer cancel()
	cmd := exec.CommandContext(ctx, "python3", args...)
	cmd.Dir = s.LibraryDir()
	cmd.Stdin = strings.NewReader("__file__ = 'tools/library.py'\n" + string(script))
	output, err := cmd.CombinedOutput()
	message := strings.TrimSpace(string(output))
	if err != nil {
		if ctx.Err() != nil {
			return result, ctx.Err()
		}
		if message == "" || strings.Contains(message, "No module named 'fcntl'") {
			return result, errors.New("导入需要在 Linux 或 macOS 服务端安装 Python 3.9+，也可使用 Docker 部署")
		}
		if i := strings.LastIndex(message, "Traceback (most recent call last)"); i >= 0 {
			message = message[strings.LastIndex(message, "\n")+1:]
		}
		return result, errors.New(message)
	}
	if req.Action == "preview" {
		idx := strings.LastIndex(message, "preview_token: ")
		if idx < 0 {
			return result, errors.New("预览未返回令牌")
		}
		result.PreviewToken = message[idx+len("preview_token: "):]
		message = strings.TrimSpace(message[:idx])
	}
	result.Message = message
	return result, nil
}
