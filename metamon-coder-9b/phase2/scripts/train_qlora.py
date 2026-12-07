#!/usr/bin/env python3
"""
train_qlora.py — QLoRA SFT for Metamon-Coder-9B (Colab free-tier profile).

Designed for a free Google Colab T4 (16 GB):
  * 4-bit NF4 load (bitsandbytes), LoRA r=16 / alpha=32 on all linear layers
  * max_len 2048, per-device batch 1, grad accum 16 (effective batch 16)
  * packing ON (Unsloth path) to remove padding waste — the difference
    between finishing in a day and not finishing on a T4
  * checkpoints every --save-steps steps; --resume auto-picks the newest
    checkpoint in --out so a killed Colab session loses < 1 checkpoint
    interval of work. Point --out at Google Drive from the notebook.

Two loader paths, tried in order:
  1. Unsloth FastLanguageModel (fastest, least VRAM — primary)
  2. transformers + peft + bitsandbytes (fallback if Unsloth cannot load
     the Qwen3.5 architecture; packing is disabled on this path)

Data: JSONL {"messages": [...], "tools": [...]?} rendered through the
BASE model's own chat template (the same template that ends up embedded
in the GGUF and that KernelPlus will use). Examples longer than
--max-len are dropped by prepare_data.py beforehand; anything still
longer is truncated here.

Usage (from the notebook, normally):
  python3 train_qlora.py --base huihui-ai/Huihui-Ornith-1.5-9B-abliterated \
      --data ../data/train.jsonl --out /content/drive/MyDrive/metamon-coder-9b/runs \
      --resume auto

CPU dry-run (validates data rendering only; runs anywhere):
  python3 train_qlora.py --base <repo> --data ../data/train.jsonl --out /tmp/x --dry-run
"""

import argparse
import glob
import json
import os
import sys


def parse_args():
    ap = argparse.ArgumentParser()
    ap.add_argument("--base", required=True)
    ap.add_argument("--data", required=True)
    ap.add_argument("--out", required=True, help="output dir (use Drive on Colab)")
    ap.add_argument("--epochs", type=float, default=2.0)
    ap.add_argument("--lr", type=float, default=1e-4)
    ap.add_argument("--r", type=int, default=16)
    ap.add_argument("--alpha", type=int, default=32)
    ap.add_argument("--max-len", type=int, default=2048)
    ap.add_argument("--batch", type=int, default=1)
    ap.add_argument("--grad-accum", type=int, default=16)
    ap.add_argument("--save-steps", type=int, default=400)
    ap.add_argument("--warmup-ratio", type=float, default=0.03)
    ap.add_argument("--seed", type=int, default=3407)
    ap.add_argument("--max-samples", type=int, default=0, help="0 = all")
    ap.add_argument("--resume", default=None,
                    help="'auto' = newest checkpoint-* in --out, or a checkpoint path")
    ap.add_argument("--dry-run", action="store_true")
    return ap.parse_args()


def load_rows(path, max_samples=0):
    rows = []
    with open(path, encoding="utf-8") as f:
        for i, line in enumerate(f, 1):
            line = line.strip()
            if not line:
                continue
            try:
                rows.append(json.loads(line))
            except json.JSONDecodeError as e:
                sys.exit(f"{path}:{i}: invalid JSON: {e}")
            if max_samples and len(rows) >= max_samples:
                break
    if not rows:
        sys.exit(f"{path}: no rows")
    return rows


def render_all(tokenizer, rows):
    texts = []
    for i, row in enumerate(rows):
        msgs, tools = row["messages"], row.get("tools")
        try:
            text = tokenizer.apply_chat_template(
                msgs, tools=tools, tokenize=False, add_generation_prompt=False)
        except TypeError:
            text = tokenizer.apply_chat_template(
                msgs, tokenize=False, add_generation_prompt=False)
        texts.append(text)
        if i == 0:
            print("=" * 30, "first rendered example", "=" * 30)
            print(text[:2000])
            print("=" * 84)
    return texts


def find_resume(out_dir, resume):
    if not resume:
        return None
    if resume != "auto":
        return resume
    cks = sorted(glob.glob(os.path.join(out_dir, "checkpoint-*")),
                 key=lambda p: int(p.rsplit("-", 1)[-1]) if p.rsplit("-", 1)[-1].isdigit() else -1)
    return cks[-1] if cks else None


def main():
    args = parse_args()
    rows = load_rows(args.data, args.max_samples)
    print(f"loaded {len(rows)} conversations from {args.data}")

    from transformers import AutoTokenizer

    tokenizer = AutoTokenizer.from_pretrained(args.base)
    texts = render_all(tokenizer, rows)
    lens = [len(tokenizer(t)["input_ids"]) for t in texts]
    total_tokens = sum(min(n, args.max_len) for n in lens)
    print(f"tokens/example: min={min(lens)} mean={sum(lens)//len(lens)} max={max(lens)}")
    print(f"approx train tokens/epoch (capped at {args.max_len}): {total_tokens/1e6:.1f}M")

    if args.dry_run:
        print("dry-run OK: data renders and tokenizes against", args.base)
        return

    resume_ckpt = find_resume(args.out, args.resume)
    if resume_ckpt:
        print("resuming from", resume_ckpt)

    from datasets import Dataset
    from trl import SFTConfig, SFTTrainer

    dataset = Dataset.from_dict({"text": texts})
    use_unsloth = True
    try:
        from unsloth import FastLanguageModel

        model, tokenizer = FastLanguageModel.from_pretrained(
            model_name=args.base, max_seq_length=args.max_len,
            load_in_4bit=True, dtype=None)
        model = FastLanguageModel.get_peft_model(
            model, r=args.r, lora_alpha=args.alpha, lora_dropout=0.0,
            bias="none",
            target_modules=["q_proj", "k_proj", "v_proj", "o_proj",
                            "gate_proj", "up_proj", "down_proj"],
            use_gradient_checkpointing="unsloth", random_state=args.seed)
    except Exception as e:  # noqa: BLE001 — fall back, don't die
        print(f"WARN: Unsloth path failed ({type(e).__name__}: {e}); "
              "falling back to transformers+peft (packing off)")
        use_unsloth = False
        import torch
        from peft import LoraConfig, get_peft_model, prepare_model_for_kbit_training
        from transformers import AutoModelForCausalLM, BitsAndBytesConfig

        compute_dtype = (torch.bfloat16 if torch.cuda.is_bf16_supported()
                         else torch.float16)
        bnb = BitsAndBytesConfig(load_in_4bit=True, bnb_4bit_quant_type="nf4",
                                 bnb_4bit_compute_dtype=compute_dtype,
                                 bnb_4bit_use_double_quant=True)
        model = AutoModelForCausalLM.from_pretrained(
            args.base, quantization_config=bnb, device_map="auto",
            dtype=compute_dtype)
        model = prepare_model_for_kbit_training(model, use_gradient_checkpointing=True)
        model = get_peft_model(model, LoraConfig(
            r=args.r, lora_alpha=args.alpha, lora_dropout=0.0, bias="none",
            task_type="CAUSAL_LM",
            target_modules=["q_proj", "k_proj", "v_proj", "o_proj",
                            "gate_proj", "up_proj", "down_proj"]))

    # trl renames/drops SFTConfig fields between versions (e.g. warmup_ratio
    # and max_seq_length); build the kwargs defensively so the same script
    # runs on the trl that Colab happens to install today.
    import dataclasses
    import inspect

    sft_fields = {f.name for f in dataclasses.fields(SFTConfig)}
    sft_kwargs = dict(
        per_device_train_batch_size=args.batch,
        gradient_accumulation_steps=args.grad_accum,
        num_train_epochs=args.epochs,
        learning_rate=args.lr,
        lr_scheduler_type="cosine",
        logging_steps=20,
        save_strategy="steps",
        save_steps=args.save_steps,
        save_total_limit=2,          # Drive space guard
        output_dir=args.out,
        report_to="none",
        seed=args.seed,
        dataset_text_field="text",
        packing=use_unsloth,         # Unsloth packing: no padding waste
        optim="paged_adamw_8bit",
    )
    # Tesla T4 (Turing) has no bf16, and its fp16 path is also broken for
    # this model: the AMP GradScaler's unscale op is not implemented for
    # the BFloat16 grads the 4-bit load produces on sm75. On non-bf16 GPUs
    # train in pure float32 (no GradScaler) and skip grad clipping, whose
    # foreach ops hit the same gap.
    import torch as _torch
    if _torch.cuda.is_available() and _torch.cuda.is_bf16_supported():
        sft_kwargs["bf16"] = True
        sft_kwargs["fp16"] = False
    else:
        # Both flags must be set explicitly: TRL's SFTConfig auto-derives
        # bf16=True when neither flag is given, which T4 then rejects.
        sft_kwargs["bf16"] = False
        sft_kwargs["fp16"] = False
        sft_kwargs["max_grad_norm"] = 0.0
    if "warmup_ratio" in sft_fields:
        sft_kwargs["warmup_ratio"] = args.warmup_ratio
    elif "warmup_steps" in sft_fields:
        steps_per_epoch = max(1, len(dataset) // (args.batch * args.grad_accum))
        sft_kwargs["warmup_steps"] = max(
            10, int(steps_per_epoch * args.epochs * args.warmup_ratio))
    if "max_seq_length" in sft_fields:
        sft_kwargs["max_seq_length"] = args.max_len
    elif "max_length" in sft_fields:
        sft_kwargs["max_length"] = args.max_len
    sft_kwargs = {k: v for k, v in sft_kwargs.items() if k in sft_fields}

    trainer_params = inspect.signature(SFTTrainer.__init__).parameters
    tok_kw = ({"processing_class": tokenizer}
              if "processing_class" in trainer_params
              else {"tokenizer": tokenizer})
    trainer = SFTTrainer(
        model=model,
        train_dataset=dataset,
        args=SFTConfig(**sft_kwargs),
        **tok_kw,
    )
    trainer.train(resume_from_checkpoint=resume_ckpt)

    adapter_dir = os.path.join(args.out, "adapter")
    model.save_pretrained(adapter_dir)
    tokenizer.save_pretrained(adapter_dir)
    with open(os.path.join(args.out, "TRAINING_DONE"), "w") as f:
        f.write("ok\n")
    print("adapter saved to", adapter_dir)


if __name__ == "__main__":
    main()
