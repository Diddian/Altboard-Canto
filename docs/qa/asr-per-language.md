# Offline ASR evaluation by spoken language

This benchmark scores transcripts from **AltCanto Board**, not models in another app. Source baseline: build 300, commit `fca05b04f174095b9aec09673064b5feffbf76dc`. The current app chooses one installed speech model, not an engine per utterance. This tool changes neither model selection nor runtime. **No iPhone latency, accuracy or winner is claimed here.**

## Run the synthetic check

From the repository root, use Python 3.9 or newer. No packages or internet:

```sh
python3 scripts/asr-eval.py --require-paired scripts/fixtures/asr-synthetic.jsonl
python3 -m unittest discover -s scripts/tests -p test_asr_eval.py
```

The example has invented transcripts and timings only, no recordings or user data.

## Local input contract

One UTF-8 JSON object per line, one result per model per identified clip:

```json
{"sample_id":"hk-018","engine":"example-q4-r1","language":"yue-HK","kind":"code_switch","reference":"我哋去 Central 搭 MTR","raw":"我哋去 Central 搭","delivered":"我哋去 Central 搭 MTR","status":"ok","latency_ms":{"warm":[170,180],"cold":[1100]}}
```

- `language`: **spoken** `yue-HK`, `zh-Hant`, `zh-Hans`, `en`, or `de`; for Mandarin these are the separate requested output-script lanes. Do not mix translation results into a dictation comparison.
- `kind`: `speech`, HK Cantonese + English `code_switch`, or `silence` (includes noise-only clips; empty reference).
- `raw`: model output before correction/formatting. `delivered`: actual final keyboard output so corrections are visible rather than conflated with ASR.
- `status` defaults to `ok`; use `no_speech` or `error` with empty raw/delivered text. A speech failure counts as all deletions; report recognizer errors and false no-speech separately. Do not omit difficult clips.
- `sample_id` and `engine` are opaque labels. Keep the same reference/kind for each clip across models; `--require-paired` rejects unequal clip sets. Compare models within the same supported language/clip set, not unrelated models in one unpaired aggregate.
- Optional `latency_ms.cold` and `latency_ms.warm` are repeated timings of **successful** mic-release → committed text, in milliseconds. Use one fixed trial for the scored text; do not copy whichever retry happened to be correct. The tool reports nearest-rank p50/p95 and sample count per bucket.

### Scoring

**CER** for Cantonese and Mandarin is Unicode NFC character edit distance, omitting whitespace, punctuation, and format/control characters. It does **not** fold Traditional/Simplified, use OpenCC, convert numbers, or normalize Cantonese vocabulary. **WER** for English and German lowercases, separates punctuation, and preserves letters/accents and internal apostrophes. **MER** is reported separately for HK Cantonese + English: one token per Han character or non-Han word/number. This is the project's explicit tokenizer, not claimed equivalent to any upstream scoring protocol. Pure-script speech and mixed clips do not share an error denominator. All errors are corpus-level edits/reference units and may exceed 100% due to insertions. For silence, any non-whitespace raw/delivered text counts as a false insert; no silence clips means a null rate. A low silence false-insert rate does not excuse engine errors.

## Candidates, exact references and policy

Use one model at a time and keep current selection defaults unchanged until measurements support a change. These immutable reference pins describe what to verify; build 300 can resolve remote `main` or accept custom ONNX repositories. Log actual installed revision plus artifact SHA-256, runtime version, build, and quantization for each run. A label matching the table is not proof of installed identity.

| Cantonese comparison lane | Pins and upstream terms | Policy |
|---|---|---|
| HK accuracy / code-switch | [HK Qwen 1.7B Q4_K_M + Q8 audio projector](https://huggingface.co/joe2643/Qwen3-ASR-1.7B-Cantonese-HK-GGUF/tree/5ac783d9aea3e614c4aaed465c5c6cd9afabd209), Apache-2.0 in model card; [BF16 benchmark pin](https://huggingface.co/koelony/Qwen3-ASR-1.7B-Cantonese-HK/tree/0b047e88d6f3b3521874a5ba7b76b963731d1516). | Test as HK specialist. Published BF16 results with Cantonese forced are not results for the app's Q4 CPU runner. Measure Traditional leakage and silence. |
| Light/fast fallback | [WSYue SenseVoice INT8 ONNX](https://huggingface.co/csukuangfj/sherpa-onnx-sense-voice-zh-en-ja-ko-yue-int8-2025-09-09/tree/355f4d4884d8afd08aef04b9007a8556d7b463b2), no license metadata in the converter's model card; [WSYue upstream](https://huggingface.co/ASLP-lab/WSYue-ASR/tree/4a74a91430485d7456cb786f1d0ff0aba1185ded) declares Apache-2.0, and [base SenseVoice](https://github.com/QwenAudio/SenseVoice) links separate FunASR model terms. | Try the installed INT8 model. No built-in punctuation in this variant. Verify exact derivative terms before redistribution; benchmark does not distribute weights. |
| Multilingual baseline | [Stock Qwen 0.6B INT8 ONNX](https://huggingface.co/csukuangfj2/sherpa-onnx-qwen3-asr-0.6B-int8-2026-03-25/tree/68818b2313fe77bd06f6a7c5068ff3ef59d02b8a) (no license label in conversion metadata) and [1.7B INT8 ONNX](https://huggingface.co/thieunv/sherpa-onnx-qwen3-asr-1.7B-int8/tree/69eb686fd94a4a865bb5340a3d6ac0d7f1fec0d5) (Apache-2.0 label). [0.6B base](https://huggingface.co/Qwen/Qwen3-ASR-0.6B/tree/5eb144179a02acc5e5ba31e748d22b0cf3e303b0) and [1.7B base](https://huggingface.co/Qwen/Qwen3-ASR-1.7B/tree/7278e1e70fe206f11671096ffdd38061171dd6e5) declare Apache-2.0. | Keep stock 0.6B in the comparison; run the bigger variant only if available and stable. Test both separately for Mandarin Trad/Simp. |

For English/German also measure [Parakeet v3 Core ML](https://huggingface.co/FluidInference/parakeet-tdt-0.6b-v3-coreml/tree/7dd20fe6b1797d35f5e3307e8b1732d9a178edfe) (CC BY 4.0 in model card; FluidAudio 0.15.5 pinned in build 300). The upstream [WSYue benchmark](https://aslp-lab.github.io/WenetSpeech-Yue/) and [Qwen benchmark](https://github.com/QwenLM/Qwen3-ASR) use other weights and/or scoring. Don't combine those tables with a phone ranking.

## Real iPhone run (not yet executed)

1. Stage licensed or consented clips **locally**, 16 kHz mono PCM WAV, identical resampling/levels across models. Start with short natural HK sentences, Cantonese/English code-switching, names, plus Mandarin Trad/Simp, English, German and silence/noise. Include 2–5 s and 10–20 s clips and one repeated longer clip; do not trim the intended silence for just one model. Keep references and clips out of Git and cloud.
2. On the iPhone 17 Pro Max, record OS, exact IPA, model/runtime/hash, language, app state, temperature and power conditions. Pre-stage models; then use airplane mode. Compare in the same keyboard host with the same VAD, language and correction settings, no translation/LLM during ASR calibration. Use a future debug-only replay hook at the actual keyboard audio input, not a separate Mac command or model demo. Capture raw output and delivered output, and verify one on-device mic → app → keyboard pass separately.
3. Alternate model order. Record cold after a verified unload; distinguish any one-time compile from cold starts. Warm runs reuse the loaded model. Record at least 20 timings per bucket for a preliminary p95; collect app-to-keyboard latency, launch/peak footprint, rejects/jetsam, and cancellation separately in device diagnostics. Only state a relative speed improvement for the same clip mix/device/conditions and comparable success rates.
4. Save only aggregate results for sharing. No personal voices, conversations, contacts or custom snippets in public fixtures. The scorer opens one local JSONL and prints counts/rates, no rows or transcript text. Privately remove session inputs when done; nothing in this package uploads or gathers data.
