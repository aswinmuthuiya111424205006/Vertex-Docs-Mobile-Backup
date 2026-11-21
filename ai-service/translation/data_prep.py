"""
JM Doxs Translation Pipeline - Data Preparation and Corpus Curation.
Prepares, cleans, normalizes, and splits multilingual parallel corpora
for 10+ languages (English, Tamil, Hindi, Telugu, Malayalam, Kannada,
Bengali, Marathi, Arabic, French).
"""

import json
import os
import re
import unicodedata
from typing import Dict, List, Tuple

from config import config

# Curated seed parallel sentences for PDF document domain across all 10 language pairs
SEED_PARALLEL_DATA: Dict[str, List[Dict[str, str]]] = {
    "en-ta": [
        {"src": "JM Doxs provides secure local document storage.", "tgt": "ஜேஎம் டாக்ஸ் பாதுகாப்பான உள்ளூர் ஆவண சேமிப்பகத்தை வழங்குகிறது."},
        {"src": "The document has been successfully encrypted with AES-256.", "tgt": "ஆவணம் AES-256 மூலம் வெற்றிகரமாக குறியாக்கம் செய்யப்பட்டுள்ளது."},
        {"src": "Please sign the agreement on the designated page.", "tgt": "குறிப்பிட்ட பக்கத்தில் ஒப்பந்தத்தில் கையொப்பமிடவும்."},
        {"src": "PDF compression completed without loss of visual quality.", "tgt": "காட்சித் தரம் குறையாமல் PDF சுருக்கம் முடிவடைந்தது."},
        {"src": "Terms and conditions are applicable to all users.", "tgt": "விதிமுறைகளும் நிபந்தனைகளும் அனைத்து பயனர்களுக்கும் பொருந்தும்."},
    ],
    "en-hi": [
        {"src": "JM Doxs provides secure local document storage.", "tgt": "जेएम डॉक्स सुरक्षित स्थानीय दस्तावेज़ भंडारण प्रदान करता है।"},
        {"src": "The document has been successfully encrypted with AES-256.", "tgt": "दस्तावेज़ को AES-256 के साथ सफलतापूर्वक एन्क्रिप्ट किया गया है।"},
        {"src": "Please sign the agreement on the designated page.", "tgt": "कृपया निर्दिष्ट पृष्ठ पर समझौते पर हस्ताक्षर करें।"},
        {"src": "PDF compression completed without loss of visual quality.", "tgt": "दृश्य गुणवत्ता के नुकसान के बिना पीडीएफ संपीड़न पूरा हुआ।"},
        {"src": "Terms and conditions are applicable to all users.", "tgt": "नियम और शर्तें सभी उपयोगकर्ताओं पर लागू होती हैं।"},
    ],
    "en-te": [
        {"src": "JM Doxs provides secure local document storage.", "tgt": "జేఎమ్ డాక్స్ సురక్షితమైన స్థానిక పత్ర నిల్వను అందిస్తుంది."},
        {"src": "The document has been successfully encrypted with AES-256.", "tgt": "పత్రం AES-256తో విజయవంతంగా గుప్తీకరించబడింది."},
        {"src": "Please sign the agreement on the designated page.", "tgt": "దయచేసి నిర్దేశిత పేజీలో ఒప్పందంపై సంతకం చేయండి."},
        {"src": "PDF compression completed without loss of visual quality.", "tgt": "దృశ్య నాణ్యత కోల్పోకుండా PDF కుదింపు పూర్తయింది."},
        {"src": "Terms and conditions are applicable to all users.", "tgt": "నిబంధనలు మరియు షరతులు వినియోగదారులందరికీ వర్తిస్తాయి."},
    ],
    "en-ml": [
        {"src": "JM Doxs provides secure local document storage.", "tgt": "ജെഎം ഡോക്സ് സുരക്ഷിതമായ ലോക്കൽ ഡോക്യുമെന്റ് സംഭരണം നൽകുന്നു."},
        {"src": "The document has been successfully encrypted with AES-256.", "tgt": "രേഖ AES-256 ഉപയോഗിച്ച് വിജയകരമായി എൻക്രിപ്റ്റ് ചെയ്തു."},
        {"src": "Please sign the agreement on the designated page.", "tgt": "നിർദ്ദിഷ്ട പേജിൽ കരാറിൽ ഒപ്പിടുക."},
        {"src": "PDF compression completed without loss of visual quality.", "tgt": "ഗുണനിലവാരം നഷ്ടപ്പെടാതെ പിഡിഎഫ് കംപ്രഷൻ പൂർത്തിയായി."},
        {"src": "Terms and conditions are applicable to all users.", "tgt": "നിബന്ധനകളും വ്യവസ്ഥകളും എല്ലാ ഉപയോക്താക്കൾക്കും ബാധകമാണ്."},
    ],
    "en-kn": [
        {"src": "JM Doxs provides secure local document storage.", "tgt": "ಜೆಎಂ ಡಾಕ್ಸ್ ಸುರಕ್ಷಿತ ಸ್ಥಳೀಯ ದಾಖಲೆ ಸಂಗ್ರಹಣೆಯನ್ನು ಒದಗಿಸುತ್ತದೆ."},
        {"src": "The document has been successfully encrypted with AES-256.", "tgt": "ದಾಖಲೆಯನ್ನು AES-256 ನೊಂದಿಗೆ ಯಶಸ್ವಿಯಾಗಿ ಎನ್‌ಕ್ರಿಪ್ಟ್ ಮಾಡಲಾಗಿದೆ."},
        {"src": "Please sign the agreement on the designated page.", "tgt": "ದಯವಿಟ್ಟು ನಿಗದಿತ ಪುಟದಲ್ಲಿ ಒಪ್ಪಂದಕ್ಕೆ ಸಹಿ ಮಾಡಿ."},
        {"src": "PDF compression completed without loss of visual quality.", "tgt": "ದೃಶ್ಯ ಗುಣಮಟ್ಟ ಕಳೆದುಕೊಳ್ಳದೆ ಪಿಡಿಎಫ್ ಸಂಕೋಚನ ಪೂರ್ಣಗೊಂಡಿದೆ."},
        {"src": "Terms and conditions are applicable to all users.", "tgt": "ನಿಯಮಗಳು ಮತ್ತು ಷರತ್ತುಗಳು ಎಲ್ಲಾ ಬಳಕೆದಾರರಿಗೆ ಅನ್ವಯಿಸುತ್ತವೆ."},
    ],
    "en-bn": [
        {"src": "JM Doxs provides secure local document storage.", "tgt": "জেএম ডক্স নিরাপদ স্থানীয় নথি সংরক্ষণ সুবিধা প্রদান করে।"},
        {"src": "The document has been successfully encrypted with AES-256.", "tgt": "নথিটি সফলভাবে AES-256 দ্বারা এনক্রিপ্ট করা হয়েছে।"},
        {"src": "Please sign the agreement on the designated page.", "tgt": "অনুগ্রহ করে নির্দিষ্ট পৃষ্ঠায় চুক্তিতে স্বাক্ষর করুন।"},
        {"src": "PDF compression completed without loss of visual quality.", "tgt": "ভিজ্যুয়াল গুণমান না হারিয়ে পিডিএফ সংকোচন সম্পন্ন হয়েছে।"},
        {"src": "Terms and conditions are applicable to all users.", "tgt": "নিয়ম ও শর্তাবলী সকল ব্যবহারকারীর জন্য প্রযোজ্য।"},
    ],
    "en-mr": [
        {"src": "JM Doxs provides secure local document storage.", "tgt": "जेएम डॉक्स सुरक्षित स्थानिक दस्तऐवज संचयन प्रदान करते."},
        {"src": "The document has been successfully encrypted with AES-256.", "tgt": "दस्तऐवज AES-256 सह यशस्वीरित्या एनक्रिप्ट केले गेले आहे."},
        {"src": "Please sign the agreement on the designated page.", "tgt": "कृपया नियुक्त पृष्ठावर करारावर स्वाक्षरी करा."},
        {"src": "PDF compression completed without loss of visual quality.", "tgt": "दृश्य गुणवत्ता कमी न होता पीडीएफ कॉम्प्रेशन पूर्ण झाले."},
        {"src": "Terms and conditions are applicable to all users.", "tgt": "नियम आणि अटी सर्व वापरकर्त्यांना लागू आहेत."},
    ],
    "en-ar": [
        {"src": "JM Doxs provides secure local document storage.", "tgt": "يوفر جي إم دوكس تخزينًا محليًا آمنًا للمستندات."},
        {"src": "The document has been successfully encrypted with AES-256.", "tgt": "تم تشفير المستند بنجاح باستخدام خوارزمية AES-256."},
        {"src": "Please sign the agreement on the designated page.", "tgt": "يرجى توقيع الاتفاقية في الصفحة المحددة."},
        {"src": "PDF compression completed without loss of visual quality.", "tgt": "اكتمل ضغط ملف PDF دون فقدان الجودة البصرية."},
        {"src": "Terms and conditions are applicable to all users.", "tgt": "الشروط والأحكام تنطبق على جميع المستخدمين."},
    ],
    "en-fr": [
        {"src": "JM Doxs provides secure local document storage.", "tgt": "JM Doxs offre un stockage local sécurisé des documents."},
        {"src": "The document has been successfully encrypted with AES-256.", "tgt": "Le document a été chiffré avec succès à l'aide d'AES-256."},
        {"src": "Please sign the agreement on the designated page.", "tgt": "Veuillez signer l'accord sur la page désignée."},
        {"src": "PDF compression completed without loss of visual quality.", "tgt": "La compression du PDF est terminée sans perte de qualité visuelle."},
        {"src": "Terms and conditions are applicable to all users.", "tgt": "Les conditions générales s'appliquent à tous les utilisateurs."},
    ],
}


def clean_text(text: str) -> str:
    """Normalizes Unicode, strips noise, and trims excess whitespaces."""
    if not text:
        return ""
    # Unicode NFC normalization
    text = unicodedata.normalize("NFC", text)
    # Remove control characters except newline and tab
    text = re.sub(r"[\x00-\x08\x0b\x0c\x0e-\x1f\x7f-\x9f]", "", text)
    # Collapse multiple spaces
    text = re.sub(r"[ \t]+", " ", text).strip()
    return text


def filter_pair(src: str, tgt: str, min_len: int = 3, max_len: int = 500) -> bool:
    """Validates length and length ratio between source and target."""
    if len(src) < min_len or len(tgt) < min_len:
        return False
    if len(src) > max_len or len(tgt) > max_len:
        return False
    ratio = len(tgt) / max(len(src), 1)
    if ratio < 0.25 or ratio > 4.0:
        return False
    return True


def prepare_dataset(
    output_dir: str = config.data_dir,
    split_ratio: Tuple[float, float, float] = (0.8, 0.1, 0.1),
) -> Dict[str, str]:
    """Prepares and saves train, val, and test datasets in JSONL format."""
    os.makedirs(output_dir, exist_ok=True)
    
    all_pairs: List[Dict[str, str]] = []
    for pair_key, samples in SEED_PARALLEL_DATA.items():
        src_lang, tgt_lang = pair_key.split("-")
        for s in samples:
            src = clean_text(s["src"])
            tgt = clean_text(s["tgt"])
            if filter_pair(src, tgt):
                all_pairs.append({
                    "src_lang": src_lang,
                    "tgt_lang": tgt_lang,
                    "src_text": src,
                    "tgt_text": tgt,
                })

    total = len(all_pairs)
    train_end = int(total * split_ratio[0])
    val_end = train_end + int(total * split_ratio[1])

    splits = {
        "train": all_pairs[:train_end] if train_end > 0 else all_pairs,
        "val": all_pairs[train_end:val_end] if val_end > train_end else all_pairs[:1],
        "test": all_pairs[val_end:] if total > val_end else all_pairs[:1],
    }

    paths = {}
    for name, data in splits.items():
        file_path = os.path.join(output_dir, f"{name}.jsonl")
        with open(file_path, "w", encoding="utf-8") as f:
            for item in data:
                f.write(json.dumps(item, ensure_ascii=False) + "\n")
        paths[name] = file_path
        print(f"[{name.upper()}] Written {len(data)} pairs -> {file_path}")

    return paths


if __name__ == "__main__":
    print("Preparing JM Doxs multilingual parallel datasets...")
    paths = prepare_dataset()
    print("Dataset preparation complete:", paths)
