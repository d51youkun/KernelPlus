#!/usr/bin/env python3
"""
prepare_data.py — Build the Metamon-Coder-9B SFT mix (1-day Colab plan).

Quality over quantity (BUILD_PLAN.md §4): ~18k strictly-selected samples
that a free-tier Colab T4 can finish in one day, instead of a large noisy
mix. Pipeline per source:

  download (streaming) -> map to {"messages": [...]} -> refusal filter
  -> length filter -> exact dedup -> near-dup (shingle) dedup -> shuffle

Outputs train.jsonl (+ held-out eval.jsonl) in the format consumed by
train_qlora.py. Runs on CPU anywhere (Colab notebook calls it as-is).

Usage:
  pip install datasets huggingface_hub
  python3 gen_tool_data.py --out ../data/tool_calls.jsonl --rounds 100
  python3 prepare_data.py --out ../data/train.jsonl --eval-out ../data/eval.jsonl

Sources (all verified on the HF API 2026-12-07, see BUILD_PLAN.md §4):
  ise-uiuc/Magicoder-OSS-Instruct-75K        MIT         problem/solution
  m-a-p/CodeFeedback-Filtered-Instruction    Apache-2.0  query/answer (filtered, test-verified)
  ise-uiuc/Magicoder-Evol-Instruct-110K      Apache-2.0  instruction/response
  sahil2801/CodeAlpaca-20k                   CC-BY-4.0   instruction/output
  Salesforce/xlam-function-calling-60k       CC-BY-4.0   generic function calling
  ../data/tool_calls.jsonl                   ours (MIT)  KernelPlus-format tool data
"""

import argparse
import hashlib
import json
import os
import random
import re
import sys

# ---------------------------------------------------------------------------
# Refusal filter — drop any example whose assistant text refuses.
# The base is abliterated; SFT must never re-teach refusal behaviour.
# ---------------------------------------------------------------------------

REFUSAL_PATTERNS = [
    r"i can'?t help (with|you)",
    r"i cannot (help|assist|provide)",
    r"i'?m (not able|unable) to (help|assist|provide)",
    r"as an ai( language model)?[,.]",
    r"i apologize,? but i (can'?t|cannot)",
    r"sorry,? (but )?i (can'?t|cannot)",
    r"it'?s not appropriate",
    r"against (my|our) (policy|guidelines)",
    r"申し訳(ありません|ございません)が.{0,20}(できません|お答えできません)",
    r"お手伝いできません",
    r"回答できません",
]
REFUSAL_RE = re.compile("|".join(REFUSAL_PATTERNS), re.IGNORECASE)


def has_refusal(messages):
    return any(
        m.get("role") == "assistant" and REFUSAL_RE.search(m.get("content") or "")
        for m in messages
    )


# ---------------------------------------------------------------------------
# Dedup — exact (normalised text hash) + near-dup (word-shingle Jaccard
# against a rolling signature index). Keeps the mix diverse on a budget.
# ---------------------------------------------------------------------------

def _norm(text):
    return re.sub(r"\s+", " ", (text or "").lower()).strip()


def exact_key(messages):
    blob = "\n".join(_norm(m.get("content")) for m in messages)
    return hashlib.md5(blob.encode()).hexdigest()


def shingles(messages, n=8):
    text = _norm(" ".join(m.get("content") or "" for m in messages))
    words = text.split()
    if len(words) < n:
        return {hashlib.md5(text.encode()).hexdigest()}
    return {
        hashlib.md5(" ".join(words[i:i + n]).encode()).hexdigest()
        for i in range(0, len(words) - n + 1, 4)
    }


class Deduper:
    def __init__(self, jaccard_threshold=0.8):
        self.seen_exact = set()
        self.shingle_index = {}   # shingle -> first row id
        self.row_shingles = []    # row id -> shingle set (sampled)
        self.threshold = jaccard_threshold

    def is_dup(self, messages):
        key = exact_key(messages)
        if key in self.seen_exact:
            return True
        sh = shingles(messages)
        # candidate rows sharing any shingle
        cand = set()
        for s in sh:
            if s in self.shingle_index:
                cand.add(self.shingle_index[s])
        for cid in cand:
            other = self.row_shingles[cid]
            inter = len(sh & other)
            union = len(sh | other)
            if union and inter / union >= self.threshold:
                return True
        rid = len(self.row_shingles)
        self.seen_exact.add(key)
        self.row_shingles.append(sh)
        for s in sh:
            self.shingle_index.setdefault(s, rid)
        return False


# ---------------------------------------------------------------------------
# Mappers
# ---------------------------------------------------------------------------

def map_instruction_output(row):
    inst = row.get("instruction") or row.get("prompt") or row.get("question")
    out = row.get("output") or row.get("response") or row.get("answer")
    if not inst or not out:
        return None
    inp = row.get("input")
    user = f"{inst}\n\n{inp}" if inp else inst
    return [{"role": "user", "content": user},
            {"role": "assistant", "content": out}]


def map_problem_solution(row):
    prob, sol = row.get("problem"), row.get("solution")
    if not prob or not sol:
        return None
    return [{"role": "user", "content": prob},
            {"role": "assistant", "content": sol}]


def map_query_answer(row):
    """CodeFeedback: query / answer."""
    q, a = row.get("query"), row.get("answer")
    if not q or not a:
        return None
    return [{"role": "user", "content": q},
            {"role": "assistant", "content": a}]


def map_xlam(row):
    """Salesforce xlam-function-calling: query / tools(JSON) / answers(JSON).
    Converted to the same messages+tools shape as our synthetic data."""
    try:
        tools = json.loads(row.get("tools") or "[]")
        answers = json.loads(row.get("answers") or "[]")
        query = row.get("query")
    except (json.JSONDecodeError, TypeError):
        return None
    if not query or not answers:
        return None
    tool_defs = []
    for t in tools:
        tool_defs.append({"type": "function", "function": {
            "name": t.get("name"), "description": t.get("description", ""),
            "parameters": t.get("parameters", {})}})
    calls = [{"name": a.get("name"), "arguments": a.get("arguments", {})}
             for a in answers]
    if not calls:
        return None
    return {"messages": [
        {"role": "user", "content": query},
        {"role": "assistant", "content": "", "tool_calls": calls},
    ], "tools": tool_defs}


MAPPERS = {
    "instruction_output": map_instruction_output,
    "problem_solution": map_problem_solution,
    "query_answer": map_query_answer,
    "xlam": map_xlam,
}

# 1-day quality-first mix (BUILD_PLAN.md §4). Caps are POST-filter targets.
SOURCES = [
    ("ise-uiuc/Magicoder-OSS-Instruct-75K", "train", 9000, "problem_solution"),
    ("m-a-p/CodeFeedback-Filtered-Instruction", "train", 4000, "query_answer"),
    ("ise-uiuc/Magicoder-Evol-Instruct-110K", "train", 2500, "instruction_output"),
    ("sahil2801/CodeAlpaca-20k", "train", 1000, "instruction_output"),
    ("Salesforce/xlam-function-calling-60k", "train", 500, "xlam"),
]

MAX_CHARS = 10000  # ~2048 tokens of code; longer examples dropped, not truncated


def too_long(messages):
    return sum(len(m.get("content") or "") for m in messages) > MAX_CHARS


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", required=True)
    ap.add_argument("--eval-out", default=None)
    ap.add_argument("--tool-data", default=os.path.join(
        os.path.dirname(os.path.abspath(__file__)), "..", "data",
        "tool_calls.jsonl"))
    ap.add_argument("--seed", type=int, default=42)
    ap.add_argument("--eval-frac", type=float, default=0.01)
    args = ap.parse_args()

    from datasets import load_dataset

    rng = random.Random(args.seed)
    dedup = Deduper()
    rows, stats = [], {}

    for hf_id, split, n, mapper_name in SOURCES:
        mapper = MAPPERS[mapper_name]
        try:
            ds = load_dataset(hf_id, split=split, streaming=True)
        except Exception as e:  # noqa: BLE001
            print(f"WARN: cannot load {hf_id}: {e}", file=sys.stderr)
            stats[hf_id] = "load-failed"
            continue
        kept = d_ref = d_long = d_dup = 0
        for row in ds:
            if kept >= n:
                break
            mapped = mapper(row)
            if not mapped:
                continue
            conv = mapped if isinstance(mapped, dict) else {"messages": mapped}
            msgs = conv["messages"]
            if has_refusal(msgs):
                d_ref += 1
                continue
            if too_long(msgs):
                d_long += 1
                continue
            if dedup.is_dup(msgs):
                d_dup += 1
                continue
            rows.append(conv)
            kept += 1
        stats[hf_id] = (f"kept={kept} refusal={d_ref} long={d_long} dup={d_dup}")
        print(f"{hf_id}: {stats[hf_id]}", file=sys.stderr)

    try:
        with open(args.tool_data, encoding="utf-8") as f:
            tool_rows = [json.loads(l) for l in f if l.strip()]
        kept = 0
        for conv in tool_rows:
            if not dedup.is_dup(conv["messages"]):
                rows.append(conv)
                kept += 1
        stats["tool_calls(ours)"] = f"kept={kept}/{len(tool_rows)}"
        print(f"tool data: {stats['tool_calls(ours)']}", file=sys.stderr)
    except FileNotFoundError:
        print(f"WARN: tool data not found at {args.tool_data} "
              "(run gen_tool_data.py first)", file=sys.stderr)

    rng.shuffle(rows)
    n_eval = int(len(rows) * args.eval_frac)
    eval_rows, train_rows = rows[:n_eval], rows[n_eval:]

    with open(args.out, "w", encoding="utf-8") as f:
        for r in train_rows:
            f.write(json.dumps(r, ensure_ascii=False) + "\n")
    print(f"wrote {len(train_rows)} train rows to {args.out}", file=sys.stderr)
    if args.eval_out:
        with open(args.eval_out, "w", encoding="utf-8") as f:
            for r in eval_rows:
                f.write(json.dumps(r, ensure_ascii=False) + "\n")
        print(f"wrote {len(eval_rows)} eval rows to {args.eval_out}", file=sys.stderr)
    print(json.dumps(stats, indent=2, ensure_ascii=False))


if __name__ == "__main__":
    main()
