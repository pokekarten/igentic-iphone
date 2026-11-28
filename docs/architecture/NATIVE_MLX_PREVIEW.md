# Optional native MLX preview

The normal iGentic target stays dependency-free with respect to MLX. For
native runtime acceptance, the same source can be built with the existing
pinned Model Lab package linked into a separately identified preview.
This links the research library, not a fully split production runtime;
only the fixed owner-started Qwen diagnostic is connected to its UI.

## Build

In a clean checkout with Xcode 27 and its iPhoneOS SDK:

```sh
python3 scripts/prepare_native_mlx_preview.py
xcodebuild -project app/iGenticDiagnostics/iGenticDiagnosticsMLX.xcodeproj \
  -scheme iGenticDiagnostics -configuration Debug -sdk iphoneos \
  -destination 'generic/platform=iOS' -jobs 2 \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
```

The generator refuses unexpected layout and existing output. It does not
edit the base project or plist, sign or install an app. Its generated
project has a distinct bundle identifier and display name, no handoff URL
registration, and the preview flag omits automatic App Shortcuts. The
existing intent definitions remain present. Do not treat this preview as
a replacement for the primary app. Its private app data starts separately;
import the exact resident Qwen folder in this preview's Model Center.
Build-time package resolution needs a network/cache, not runtime inference.
Direct MLX dependency pins are inherited from the existing package;
transitive resolution still needs review. No weights are downloaded by
this workflow and no artifact is signed or installed in CI.

## Execution boundary

The base build injects no runtime. The optional build injects a single
trusted native closure into the Model Center. An explicit button invokes
only the fixed extended read-only diagnostic through the existing MLX
proposal adapter, deterministic policy and journal; there is no general
free-text model endpoint. A model-store advisory lease spans exact pinned
byte verification, loading and the entire awaited diagnostic. Cooperating
imports/reverification cannot run concurrently; callers must not retain
the directory or launch work that outlives the lease. The lab adapter also
rehashes before loading. Low Power Mode is an admission block for this
preview; the existing dynamic memory/thermal checks apply before load and
during generation. No promise of synchronous cancellation, memory release,
GPU cache clearing or uninterrupted background execution is made.

The UI accepts only a matching completed extended journal receipt with
four model turns; cancellation, missing bytes, failed proposal or busy
journal produces no confirmed report or automatic replay. The report stays
in the foreground app and is cleared on scene loss. Recover interrupted
diagnostic records through the existing native Agent Home flow.

## Acceptance still required

Run the new hosted compile job and verify both base and optional builds.
A physical signed preview must independently import the verified resident
Qwen artifact, then run the fixed diagnostic in airplane mode, Wi-Fi off,
with Apple Intelligence disabled in a separate run. Check the visible
report and exact journal, two fresh runs, cancellation/scene loss, busy
lease, corrupt/missing weights and resource blocks. No raw device report
or model output should be published. Passing the fixed task does not
qualify arbitrary routing, reasoning, document processing or tool calls.
