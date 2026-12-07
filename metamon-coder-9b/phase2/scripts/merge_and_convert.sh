#!/usr/bin/env bash
# merge_and_convert.sh — LoRA merge -> HF -> GGUF (F16) -> Q4_K_M + Q5_K_M.
#
# Runs on the GPU box right after train_qlora_unsloth.py (merge in bf16),
# or anywhere with ~40 GB free disk and enough RAM to hold the merged
# model in fp16 (~18 GB) for the CPU quantize step. NOT runnable on the
# 6 GB build VM — see BUILD_PLAN.md §6 for what the VM can/cannot do.
#
# Usage:
#   ./merge_and_convert.sh <base_model> <adapter_dir> <out_prefix>
# Example:
#   ./merge_and_convert.sh huihui-ai/Huihui-Ornith-1.5-9B-abliterated \
#       <drive>/runs/adapter ../models/Metamon-Coder-9B
#
# Produces:
#   <out_prefix>-F16.gguf  <out_prefix>-Q4_K_M.gguf  <out_prefix>-Q5_K_M.gguf
# Requires: llama.cpp cloned at $LLAMA_CPP (default ~/llama.cpp) with
# convert_hf_to_gguf.py and llama-quantize built.
set -euo pipefail

BASE="${1:?base model repo/path}"
ADAPTER="${2:?adapter dir}"
OUT_PREFIX="${3:?output prefix, e.g. ../models/Metamon-Coder-9B}"
LLAMA_CPP="${LLAMA_CPP:-$HOME/llama.cpp}"
MERGED="$(dirname "$OUT_PREFIX")/$(basename "$OUT_PREFIX")-merged-hf"

echo "== merge LoRA into base (bf16) =="
python3 - "$BASE" "$ADAPTER" "$MERGED" <<'PY'
import sys, torch
from peft import PeftModel
from transformers import AutoModelForCausalLM, AutoTokenizer

base, adapter, out = sys.argv[1], sys.argv[2], sys.argv[3]
model = AutoModelForCausalLM.from_pretrained(base, torch_dtype=torch.bfloat16)
model = PeftModel.from_pretrained(model, adapter)
model = model.merge_and_unload()
model.save_pretrained(out)
AutoTokenizer.from_pretrained(base).save_pretrained(out)
print("merged ->", out)
PY

echo "== HF -> GGUF F16 =="
python3 "$LLAMA_CPP/convert_hf_to_gguf.py" "$MERGED" \
    --outfile "${OUT_PREFIX}-F16.gguf" --outtype f16

echo "== quantize Q4_K_M (primary, KernelPlus) =="
"$LLAMA_CPP/build/bin/llama-quantize" "${OUT_PREFIX}-F16.gguf" "${OUT_PREFIX}-Q4_K_M.gguf" Q4_K_M

echo "== quantize Q5_K_M (quality variant) =="
"$LLAMA_CPP/build/bin/llama-quantize" "${OUT_PREFIX}-F16.gguf" "${OUT_PREFIX}-Q5_K_M.gguf" Q5_K_M

ls -lh "${OUT_PREFIX}"-*.gguf
echo "done. Verify with eval before publishing (BUILD_PLAN.md §7)."
