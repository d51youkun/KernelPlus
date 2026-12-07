# Metamon-Coder-9B (Phase 2 build)

Original 9B code-specialised GGUF for KernelPlus on iPad Pro M5:
QLoRA SFT on the abliterated Ornith-1.5-9B base (Qwen3.5, MIT), trained
for no-refusal direct coding answers, GPT-OSS-style analysis/final
channel separation, and tool calling (KernelPlus JS loop, web-search
citations, IPA analysis and GitHub-Actions IPA builds).

**Start here:** open the build notebook in Google Colab (free T4) and
run the cells top to bottom:

https://colab.research.google.com/github/d51youkun/KernelPlus/blob/main/metamon-coder-9b/phase2/notebooks/metamon_coder_9b_build.ipynb

Full design, data mix, time budget and honest limitations:
[`phase2/BUILD_PLAN.md`](phase2/BUILD_PLAN.md)

Status: pipeline ready and locally validated (data rendering against
the real base tokenizer). **Training has not run yet** — the trained
model exists only after the notebook completes on Colab.
