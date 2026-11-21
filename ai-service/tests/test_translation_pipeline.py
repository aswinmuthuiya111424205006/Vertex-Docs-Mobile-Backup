"""
Unit tests for JM Doxs Multilingual Translation Pipeline.
"""

import os
import sys
import pytest

# Add translation directory to path
sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "translation")))

from config import config
from data_prep import clean_text, filter_pair, prepare_dataset
from evaluate import compute_bleu, compute_chrf
from inference import TranslationInferenceEngine


def test_clean_text_normalizes():
    raw = "  JM   Doxs\x00 Document  \n"
    cleaned = clean_text(raw)
    assert "\x00" not in cleaned
    assert "JM Doxs Document" in cleaned


def test_filter_pair_validates_ratio():
    assert filter_pair("Hello world", "வணக்கம் உலகம்") is True
    # Extreme length mismatch
    assert filter_pair("Hi", "a" * 100) is False


def test_dataset_preparation(tmp_path):
    out_dir = str(tmp_path / "data")
    paths = prepare_dataset(out_dir)
    assert os.path.exists(paths["train"])
    assert os.path.exists(paths["val"])
    assert os.path.exists(paths["test"])


def test_metrics_computation():
    ref = "JM Doxs provides secure local document storage."
    hyp = "JM Doxs provides secure local document storage."
    assert compute_bleu(hyp, ref) >= 99.0
    assert compute_chrf(hyp, ref) >= 99.0


def test_inference_engine_10_languages():
    engine = TranslationInferenceEngine()
    test_phrase = "JM Doxs provides secure local document storage."
    
    languages = ["ta", "hi", "te", "ml", "kn", "bn", "mr", "ar", "fr"]
    for lang in languages:
        translated = engine.translate_text(test_phrase, lang)
        assert len(translated) > 0
        assert translated != ""
