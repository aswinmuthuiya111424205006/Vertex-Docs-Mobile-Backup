"""
JM Doxs PDF Translator - Multilingual Model Training & Fine-Tuning Configuration.
Supports NLLB-200 (600M / 1.3B) and IndicTrans2 for 10+ languages:
English (en), Tamil (ta), Hindi (hi), Telugu (te), Malayalam (ml),
Kannada (kn), Bengali (bn), Marathi (mr), Arabic (ar), French (fr).
"""

import os
from dataclasses import dataclass, field
from typing import Dict, List


@dataclass
class TranslationModelConfig:
    # Model Selection: 'facebook/nllb-200-distilled-600M', 'facebook/nllb-200-1.3B', or 'ai4bharat/indictrans2-en-indic-1B'
    base_model_name: str = os.getenv("BASE_MODEL_NAME", "facebook/nllb-200-distilled-600M")
    
    # Supported Languages: BCP-47 / NLLB FLORES language codes mapping
    # 10 core languages required by JM Doxs
    language_code_map: Dict[str, str] = field(default_factory=lambda: {
        "en": "eng_Latn",
        "ta": "tam_Taml",
        "hi": "hin_Deva",
        "te": "tel_Telu",
        "ml": "mal_Mlym",
        "kn": "kan_Knda",
        "bn": "ben_Beng",
        "mr": "mar_Deva",
        "ar": "arb_Arab",
        "fr": "fra_Latn",
        "gu": "guj_Gujr",
        "es": "spa_Latn",
        "de": "deu_Latn",
    })

    # LoRA / PEFT Parameters
    lora_r: int = 16
    lora_alpha: int = 32
    lora_dropout: float = 0.05
    target_modules: List[str] = field(default_factory=lambda: ["q_proj", "v_proj", "k_proj", "out_proj"])
    
    # 4-bit / 8-bit Quantization (bitsandbytes)
    load_in_4bit: bool = True
    load_in_8bit: bool = False
    bnb_4bit_compute_dtype: str = "bfloat16"
    bnb_4bit_quant_type: str = "nf4"
    use_nested_quant: bool = False

    # Training Hyperparameters
    batch_size: int = 4
    gradient_accumulation_steps: int = 8
    learning_rate: float = 2e-4
    weight_decay: float = 0.01
    warmup_ratio: float = 0.05
    num_train_epochs: int = 3
    max_source_length: int = 256
    max_target_length: int = 256
    fp16: bool = False
    bf16: bool = True
    logging_steps: int = 10
    eval_steps: int = 100
    save_steps: int = 100
    save_total_limit: int = 2

    # Paths
    data_dir: str = os.path.join(os.path.dirname(__file__), "data")
    output_dir: str = os.path.join(os.path.dirname(__file__), "checkpoints")
    export_dir: str = os.path.join(os.path.dirname(__file__), "models")

    # Evaluation
    metrics: List[str] = field(default_factory=lambda: ["bleu", "chrf", "ter"])


config = TranslationModelConfig()
