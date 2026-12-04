# Native offline model routing and qualification

The baseline iGentic application must remain useful without any language model,
Apple Intelligence, network, ChatGPT, Siri or Mac. Here, offloading means
choosing a local computation engine, not sending a task to a remote service.

## Evidence-based priorities

Reference: [physical resource measurements](../reports/2026-11-28-physical-acceptance.md)
and [Model Lab quality evidence](../../Tools/MLXModelLab/README.md).
The eleven-provider resource pilot completed 33/33 short requests. Neither
completion nor speed proves task correctness. The installed lab binary in
the latest physical report was not bound to the exact current source SHA.
The following are proposed qualification roles, not enabled product providers.

| Candidate | Measured app footprint / resource-pilot time | Role and constraints |
|---|---|---|
| Apple Foundation Models | 17 MB / 4.13 s; system costs excluded | Default semantic extraction and reasoning candidate; 8/16 closed-answer pilot, bounded diagnostic completed; check local availability |
| Qwen3 0.6B | 592 MB / 2.61 s | First custom candidate for narrowly typed planning; physical four-step diagnostic succeeded; 10/24 broader agent pilot |
| LFM2.5 350M | 387 MB / 1.02 s | Classification research, not automatic production tool selection; 8/12 classification including only 2/6 additional fixtures; license conditions |
| Granite 350M | 382 MB / 2.64 s | Compact classification comparison |
| Falcon tool 90M | 139 MB / 3.51 s | Experimental narrow router; 0/4 native tool smoke, decoder compatibility not established |
| SmolLM 135M | 205 MB / 2.28 s | Very small classification comparison, not complex planning |
| Qwen3.5 0.8B | 705 MB / 3.97 s | Alternate planner, 12/24 broader agent pilot; unsafe proposals must not become executable actions |
| MiniCPM5 1B | 811 MB / 2.57 s | Native tool-format candidate; 4/4 smoke but only 5/24 broader pilot |
| LFM2.5 1.2B | 842 MB / 1.93 s | Research summary/extraction; 7/24 agent and 3/16 reasoning; license conditions |
| Qwen3.5 2B | 1353 MB / 5.41 s | Medium resource text/reasoning comparison; 4/16 reasoning |
| Qwen3 4B Instruct 2507 | 2551 MB / 8.28 s | Explicit high-resource reasoning comparison; 6/16 reasoning and separate 3/3 smoke; no established general quality advantage over Apple |

Resource times are the short workload's reported elapsed values, not equal
token-rate or energy measurements. Apple was stronger in the recorded strict
16-case reasoning comparison; do not make 4B the default solely because it is
larger. The tests are small, with template/format and thinking-mode effects.

## Current implementation

- OfflineModelRouter reuses pinned exact model IDs, revisions and artifact
  verification. Provisional preference orders are separate per role; native
  deterministic tools need no model. DeviceModelGovernor provides the
  resource admission class; unavailable, delegated, unqualified, unlicensed,
  disabled, wrong-pin and excessive-memory candidates are rejected.
- The journaled document controller now accepts a trusted in-process provider
  with a typed source-selection adapter. It selects once before reading,
  rechecks the same provider's runtime and current budget before inference,
  never retries another provider after failure and rejects invalid indices
  through the existing document workflow. The model-free route is unchanged.
- The explicit experimental MLX diagnostic path additionally accepts LFM
  350M/1.2B, Qwen3.5 2B, Qwen3 4B and MiniCPM5 research candidates using the
  same exact artifact catalog and existing live memory/thermal checks.
  This is a fixed JSON proposal compatibility pilot, not native tool-template
  qualification. The existing automatic lab selection is unchanged.
- Role qualification, consent, licensing and offline evidence are supplied
  by trusted in-process code. These are not signed records or an automatic
  license/qualification authority. No real product admissions are manufactured.
  A production caller must bind quality evidence to the exact model/runtime,
  task schema, locale, tokenizer/template and OS, reverify bytes at load, use
  a private controlled directory, measure live resources and enforce a
  single active custom inference lease. No guarantee of unloading or
  power/thermal safety follows from the static memory classes.
- The main app still does not link the MLX library. The new controller entry
  has no production UI caller yet. Existing Apple and deterministic paths
  continue to operate; custom weights in the separate lab sandbox are not
  accessible to the main app by default. Do not copy model weights into Git.
  The actual optional product adapter, in-app model provisioning and native
  build/device validation are the next tasks.

## Next model research (no downloads or qualification claims)

1. [Qwen3-Embedding-0.6B](https://huggingface.co/Qwen/Qwen3-Embedding-0.6B)
   for multilingual semantic local retrieval; compare against the existing
   literal note search before adding an index.
2. [LFM2.5-Embedding-350M](https://huggingface.co/LiquidAI/LFM2.5-Embedding-350M)
   as a smaller retrieval comparison; verify exact license and runtime.
3. [FunctionGemma 270M](https://huggingface.co/google/functiongemma-270m-it)
   remains gated by #326; do not bypass the license terms or substitute
   weights. Specialize a fixed typed action schema only after admission.
4. [LFM2.5 VL 450M](https://huggingface.co/LiquidAI/LFM2.5-VL-450M)
   is a later image-understanding experiment; Apple Vision already provides
   native OCR and should remain the default for literal text recognition.
5. [MLX Swift examples](https://github.com/ml-explore/mlx-swift-examples)
   and [MLX Swift LM](https://github.com/ml-explore/mlx-swift-lm) are useful
   integration references. Review against our pinned runtime; do not
   silently update dependencies.

## Next acceptance

Build the optional runtime adapter on the exact pinned dependencies, verify
local loading and cancellation, and use synthetic tasks with a held-out
German/English test set. Measure exact source-selection accuracy, abstention,
invalid proposals, memory, latency and resource stops. Qualification is
specific to the role; record negative cases as well. Test in airplane mode
with Wi-Fi off, separately with Apple Intelligence disabled, with the
actual product app and resident weights. If a provider cannot qualify, keep
it unavailable rather than sending the user's data elsewhere.
