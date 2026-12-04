# Local Model Center V1

This native screen is a first offline provisioning step, not an inference
runtime or a claim that research models are production-qualified.

From Agent Home > Direkt öffnen > Lokale Modelle, the owner can select an
already resident Qwen3 0.6B model folder in Files, or explicitly reverify
an installed artifact. The compiled pin is mlx-community/Qwen3-0.6B-4bit
revision 73e3e38d981303bc594367cd910ea6eb48349da8: nine files, 351383618
bytes, Apache-2.0. Preserve the upstream license/attribution obligations.
The selected folder may contain other entries; only the nine compiled
manifest names are copied. iOS file providers may fetch their own data;
iGentic does not make a download request. A cloud-only folder is not a
guaranteed offline source.

The store requires a private app-owned root, nonblocking cooperative
lease, 64 MiB free-space reserve, regular nonlinked input files of the
exact pinned size and bounded streaming copies in a private staging
directory. On iOS files receive complete file protection, and the model
root is excluded from backup. The existing pinned SHA256 verifier checks
the staged bytes; only a matching receipt can be published by same-volume
rename. Existing destinations are never automatically replaced. No
successful verification is cached. Cancellation checks occur during copy
and before publication; an already published artifact is not rolled back.
Hashing and OS file-provider operations may take time. A process kill
can leave a private staging directory; no automatic deletion of old
staging or installed models is provided yet. This is not power-loss
durability or defense against an unrelated writer in a hostile ancestor.

Linux tests exercise actual small fixture copies, no overwrite, incorrect
verification receipts/content, missing/oversized files, symlinks, hardlinks,
FIFO, unsafe root and lock contention. The fixture seam does not claim
cryptographic verification of actual Qwen weights. The production import
fails closed without CryptoKit; an additional CryptoKit-conditional
synthetic digest test is available on Apple platforms. iOS UI is syntax
parsed only until hosted Xcode verification.

## Next acceptance

- Build the combined source in Xcode and confirm the screen opens.
- On a physical iPhone, supply the reviewed exact resident folder through
  Files; test successful import and independent rehash after restart,
  cancellation, corrupted/incomplete folder and repeated import.
- Repeat with airplane mode and Wi-Fi off, using resident files.
- Test file protection and available-space failure without modifying
  unrelated data. Record only sanitized result metadata.
- Add an optional product MLX adapter using the pinned lab dependencies,
  a verification/load lease and role-specific evaluation. Keep the
  deterministic native core available if MLX is absent.
- Provide explicit cleanup/removal and eventually resumable reviewed
  downloads as separate features. No weights or user files belong in Git.

## Read-only import capacity preflight

The Model Center can show exact available filesystem bytes and required
bytes for the fixed artifact plus reserve (currently 418492482).
Accessibility IDs: igentic-model-center-capacity and
igentic-model-center-capacity-status. This check creates no model root,
does not reserve space, and uses the nearest existing directory when the
root does not yet exist. Rejects a non-directory or symlink at the checked
path; not protection against hostile ancestor replacement. The import
independently rechecks capacity on its actual leased root and reports
insufficient space explicitly. An adequate reading is only a momentary
capacity observation, not an approved source, successful import or
runtime admission. Continue only with explicitly selected fully resident
Files folder, never a cloud placeholder. WLAN need not be disabled for
this development test; full offline acceptance remains separate.
