package syncengine_test

import (
	"bytes"
	"context"
	"errors"
	"testing"

	"way2offer-web/internal/syncengine"
)

func TestM2EncryptionPassphraseRecoveryAndAADTamperDetection(t *testing.T) {
	kr, cm, recKey, err := syncengine.CreateRepoCrypto("repo-enc", 1, "correct-horse-battery")
	if err != nil {
		t.Fatalf("CreateRepoCrypto: %v", err)
	}
	manifest := syncengine.RepositoryManifest{Protocol: 1, RepoID: "repo-enc", Epoch: 1, Crypto: cm}

	// Wrong passphrase fails cleanly
	if _, err := syncengine.UnlockWithPassphrase(manifest, "wrong-passphrase"); !errors.Is(err, syncengine.ErrWrongPassphrase) {
		t.Fatalf("expected ErrWrongPassphrase, got %v", err)
	}
	// Correct passphrase unwraps exact MasterKey
	krPass, err := syncengine.UnlockWithPassphrase(manifest, "correct-horse-battery")
	if err != nil || !bytes.Equal(krPass.MasterKey, kr.MasterKey) {
		t.Fatalf("passphrase unlock mismatch: err=%v", err)
	}
	// Recovery key unwraps exact MasterKey
	krRec, err := syncengine.UnlockWithRecoveryKey(manifest, recKey)
	if err != nil || !bytes.Equal(krRec.MasterKey, kr.MasterKey) {
		t.Fatalf("recovery key unlock mismatch: err=%v", err)
	}

	// Seal & open with AAD binding
	plain := []byte(`{"secret":"敏感项目题干内容"}`)
	sealed, err := kr.SealPayload("pack", "v1/1/changes/devA/1-1-abc.pack", plain)
	if err != nil {
		t.Fatalf("SealPayload: %v", err)
	}
	if bytes.Contains(sealed, []byte("敏感项目")) {
		t.Fatalf("plaintext leaked inside ciphertext!")
	}
	opened, err := kr.OpenPayload("pack", "v1/1/changes/devA/1-1-abc.pack", sealed)
	if err != nil || !bytes.Equal(opened, plain) {
		t.Fatalf("OpenPayload failed: err=%v", err)
	}
	// Path swap (different AAD) MUST fail GCM authentication!
	if _, err := kr.OpenPayload("pack", "v1/1/changes/devB/1-1-abc.pack", sealed); !errors.Is(err, syncengine.ErrCorruptedCipher) {
		t.Fatalf("expected ErrCorruptedCipher on AAD path swap, got %v", err)
	}
	// Flipped bit MUST fail GCM authentication!
	tampered := append([]byte(nil), sealed...)
	tampered[len(tampered)-1] ^= 0xff
	if _, err := kr.OpenPayload("pack", "v1/1/changes/devA/1-1-abc.pack", tampered); !errors.Is(err, syncengine.ErrCorruptedCipher) {
		t.Fatalf("expected ErrCorruptedCipher on bit flip, got %v", err)
	}

	// Repo-scoped HMAC object IDs differ across repos with different master keys
	id1, _ := kr.HMACObjectID(plain)
	kr2, _, _, _ := syncengine.CreateRepoCrypto("repo-other", 1, "correct-horse-battery")
	id2, _ := kr2.HMACObjectID(plain)
	if id1 == id2 || len(id1) != 64 {
		t.Fatalf("expected distinct 64-char repo-scoped HMAC object IDs, got %s vs %s", id1, id2)
	}
}

func TestM2EncryptedRemoteFullEngineSync(t *testing.T) {
	ctx := context.Background()
	rawRemote := syncengine.NewMemoryRemote()
	kr, _, _, err := syncengine.CreateRepoCrypto("repo-m1", 1, "my-strong-passphrase")
	if err != nil {
		t.Fatalf("CreateRepoCrypto: %v", err)
	}
	encA := syncengine.NewEncryptedRemote(rawRemote, kr)
	encB := syncengine.NewEncryptedRemote(rawRemote, kr)

	a := newPeerWithRemote(t, encA, "devA", "zh", testGoal1, 3)
	b := newPeerWithRemote(t, encB, "devB", "en", testGoal2, 3)

	_, _ = a.eng.AddTaskProgress(testGoal1, testTask1, testDay, testTZ, 2, "", "enc-a-1")
	_, _ = b.eng.AddTaskProgress(testGoal1, testTask1, testDay, testTZ, 1, "", "enc-b-1")
	syncAll(t, a, b)

	if a.task1Completed() != 6 || b.task1Completed() != 6 {
		t.Fatalf("encrypted sync failed: A=%d B=%d", a.task1Completed(), b.task1Completed())
	}
	// Verify wire bytes in rawRemote contain zero plaintext task/op strings!
	entries, _ := rawRemote.List(ctx, "v1/1/")
	if len(entries) < 4 {
		t.Fatalf("expected encrypted heads and packs in remote, got %d", len(entries))
	}
	for _, ent := range entries {
		wire, _, _ := rawRemote.Get(ctx, ent.Path)
		if bytes.Contains(wire, []byte("task.progress.add")) || bytes.Contains(wire, []byte("enc-a-1")) {
			t.Fatalf("plaintext leaked on wire at %s", ent.Path)
		}
	}
}
