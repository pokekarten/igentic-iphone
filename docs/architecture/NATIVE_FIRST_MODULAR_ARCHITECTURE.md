# Native-first architecture review and development stages — 2026-11-28

## Decision

One agent kernel, one native tool/policy authority, interchangeable inference
and integration adapters. Offline is a product property, not merely a model
label. The base app must remain useful without a model, Apple Intelligence,
network, Siri, ChatGPT, an account or a Mac after provisioning. Locally
resident files, model weights, voice and translation resources are
prerequisites for their respective features, not hidden network fallbacks.

Maintain separate axes: permitted model execution, permitted network/egress,
tool authorization, task/energy/context budget. Internet availability does
not itself authorize use. Online features are additive, not dependencies.

## Research and implications

| Source | Useful pattern | Boundary / decision |
|---|---|---|
| [loopl](https://loopl.dev/) and [SDK start](https://loopl.dev/start/) | Swift model/tool abstractions, offline mode, small selected tool set, local loading | Project describes offline behavior; no independent iPhone Air validation here. Adopt bounded registered tools, not permissive parser repair or unbounded loops |
| [mobileLLM](https://github.com/nanguoyu/mobileLLM) | Catalog, download choices, permissions, workflow workspace | Its showcased cloud workflow is not evidence of offline agent completion. Reuse design patterns, not entire app |
| [PalmClaw paper](https://arxiv.org/html/2607.13027) | Native sessions, memory, skills, typed tools and iterative loop | Section 3.1 explicitly uses remote LLM API; native orchestration is not local inference. AGPLv3; do not copy code without license review |
| [LocalLLMClient](https://github.com/tattn/LocalLLMClient) | MLX and llama.cpp behind Swift API | Experimental API; portable fallback research, not a required new dependency |
| [Google AI Edge Gallery](https://github.com/google-ai-edge/gallery) | On-device catalog, model benchmarks, specialized mobile actions | Do not assume Android feature parity on iOS; FunctionGemma license gate remains #326 |
| [Apple SystemLanguageModel](https://developer.apple.com/documentation/foundationmodels/systemlanguagemodel) | Native on-device generation | Check actual model availability, locale, resource and OS version; the broader Foundation Models framework now includes network providers |
| [WWDC26 Foundation Models update](https://developer.apple.com/videos/play/wwdc2026/241/) | Provider abstraction, structured generation, context inspection | Evaluate provider APIs without letting SDK tools bypass native policy |
| [Apple Core AI model in a Foundation Models session](https://developer.apple.com/documentation/foundationmodels/running-a-core-ai-model-in-a-foundation-models-session) | Alternative custom model runtime, common session API | Compatibility, conversion and device qualification still needed |
| [Apple Background Tasks](https://developer.apple.com/documentation/backgroundtasks/performing-long-running-tasks-on-ios-and-ipados/) | Foreground-originated continued processing | Persist progress and handle expiration; no permanent background daemon |

Search methods: Parallel web search, Context web search, ordinary web search,
and exact GitHub source fetch. Design comparison only, not a code/license
audit of all external projects.

## High-value exact-pin discovery

Current Tools/MLXModelLab/Package.swift pins mlx-swift-lm at
026d599e52f3a2cebbecbd5b3f318b800a73ff02. At that exact revision the upstream
[manifest](https://github.com/ml-explore/mlx-swift-lm/blob/026d599e52f3a2cebbecbd5b3f318b800a73ff02/Package.swift)
already contains MLXFoundationModels, MLXGuidedGeneration and MLXEmbedders.
The [adapter README](https://github.com/ml-explore/mlx-swift-lm/blob/026d599e52f3a2cebbecbd5b3f318b800a73ff02/Libraries/MLXFoundationModels/README.md)
requires the 27.0 SDK and the FoundationModelsIntegration trait (default on).
The app is already targeted at iOS 27. No new revision is needed merely to
evaluate this API. Existing preview does not link that product yet.

Next isolated runtime experiment after the current preview builds: compare
the existing bounded MLX diagnostic against MLXLanguageModel guided source
selection using a direct initializer, a fixed verified app-owned directory
and a loader using LabLocalTokenizerLoader. Do not use the documented Hub
macro/download sample in the offline execution path. Pass tools: [] for the
first source-selection experiment; the native controller validates original
indices and performs actions separately. Pin context/token limits and test
cancellation. Inspect the exact upstream
[MLXLanguageModel](https://github.com/ml-explore/mlx-swift-lm/blob/026d599e52f3a2cebbecbd5b3f318b800a73ff02/Libraries/MLXFoundationModels/MLXLanguageModel.swift)
and [ModelCache](https://github.com/ml-explore/mlx-swift-lm/blob/026d599e52f3a2cebbecbd5b3f318b800a73ff02/Libraries/MLXFoundationModels/ModelCache.swift):
the cache is process-global and keyed by model identity; bound verified
location and identity, keep the store lease through awaited inference, test
evict() and memory recovery before allowing model switching. Do not assume
cache eviction guarantees physical memory release. No runtime migration
or new dependency in this review.

## Module ownership and dependency direction

- AgentCore: typed requests, model admission, routing, policy, approvals,
  budgets and deterministic decisions. Keep portable; no required MLX,
  network client or UI dependency.
- Native task/application layer: compose existing bounded tools and the
  controller, journal, source selection and workspace. One authority for
  actual side effects. Keep task-scoped context and source references.
- Device adapters: Vision, Speech, EventKit, local file import, PDFKit,
  UserNotifications, native system observations. Scope OS permission and
  app approval separately. No arbitrary app sandbox or settings access.
- Model adapters: SystemLanguageModel, optional MLX provider; possible
  Core AI/llama.cpp later. SDK-specific types stay inside adapter edges.
  Use common typed proposal/result contracts and role qualifications.
  One active custom inference lease; no silent cloud fallback.
- Storage: task metadata, private notes and later local document index.
  Separate explicit memory consent from transient session context.
  Stable record format, recovery and migration; private source data is
  not published or logged by default.
- Ingress and optional integrations: app UI, App Intents, Siri, widgets;
  later online tools, authenticated remote workers and external AI.
  An incoming transport or model does not authorize an action.

This is an incremental target over existing modules, not a proposal to
rewrite the repository. The optional preview currently links the research
library; extract a narrow runtime target only after its native build and
fixed task work. Keep the primary target buildable without MLX. Existing
connected UI and adapters still exist; complete offline-mode UI and
end-to-end transport isolation remain to implement/test.

## Stages and acceptance

| Stage | Enabled behavior | Exit gate |
|---|---|---|
| N0 Native base | deterministic tools, resident files/images, local notes/search, native speech if installed, approved reminders | exact release build, no network/Apple Intelligence, physical workflow and interruption checks |
| N1 Local system AI | only SystemLanguageModel for qualified typed local tasks | physical offline test and unavailable-model behavior, German/English role accuracy |
| N2 Independent local AI | app-owned verified Qwen first; LFM and other models only after exact-role qualification | optional native preview build, resident import, fixed diagnostic in airplane mode, single lease/cancel/resource evidence; then source selection |
| N3 Local hybrid | choose native/system/custom according to task, model and resource limits; local embeddings only after retrieval evaluation | same tasks across modes, no disallowed model/transport, measured context and memory |
| N4 Native automation | App Intents, local notifications, recoverable lifecycle, permitted background tasks | exact foreground/background/expiration/restart tests; no always-on claim |
| C1 Connected tools | opt-in online search/data access/downloads while inference stays local | explicit egress boundary and offline regression; remote data treated as untrusted |
| C2 External inference | opt-in provider or trusted worker for a task with explicit data scope/approval | no silent fallback, credential protection, verified result/receipt, offline regressions |

N0 is the first release target. N1/N2 are independent local providers, not
mandatory sequential prerequisites for native tools. Every later stage must
pass earlier offline tests. Online modes are not implemented here.

## Concrete contract improvement in this review

OfflineModelRouter.Mode distinguishes nativeOnly, appleOnly, customOnly,
onDeviceAutomatic. Native tools remain native in all modes; semantic requests
with no permitted qualified provider stop, not silently change meaning.
Mode is passed through the journaled model-document controller at admission
and recheck. LocalModelRequest now has a minimum context-budget class, and
existing runtime assessment rejects insufficient context independently of
capability/locality. These classes are declared admission metadata, not
actual tokenizer or KV-cache measurements. Existing callers retain the
previous default behavior. New mode is a tested contract for callers, not
an app-wide persisted setting, OS network firewall, or proof of zero egress.
The fixed legacy Apple path and explicit Qwen preview are still separate
entry points; unify provider callers after preview acceptance, without
bypassing policy. Add per-request capability and egress tests at every
connected adapter, not just a global UI toggle.

## Next causal work

1. Finish existing combined exact-head CI, especially the new unsigned
   MLX preview build. Fix genuine compile failures before adding runtime
   dependencies. Preserve primary app and separate preview data.
2. Run physical N0 workflow (document-to-note and search after restart)
   and N2 fixed Qwen diagnostic with resident artifacts and network off.
3. Evaluate the pinned guided-generation bridge above as a narrow optional
   adapter; do not make all Foundation Models providers implicitly trusted.
4. Add local PDF/text ingestion, time/notification and calendar read
   workflows through existing tools; then evaluate embedding retrieval.
5. Connect a clear owner-facing mode selector and all execution paths to
   the same contract; verify network isolation and explicit connected modes
   independently. Resolve #286/#287 before a main release.

See [native offline acceptance](NATIVE_OFFLINE_V1_ACCEPTANCE.md),
[model routing](NATIVE_OFFLINE_MODEL_ROUTING.md),
[model center](NATIVE_MODEL_CENTER_V1.md) and
[MLX preview](NATIVE_MLX_PREVIEW.md). This review does not certify
physical offline operation or deploy a new app.
