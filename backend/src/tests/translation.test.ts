import assert from "assert";
import {
  PdfIntelligenceService,
  SUPPORTED_LANGUAGES_META,
} from "../services/pdf-intelligence.service";

async function runTranslationTests() {
  console.log("==================================================");
  console.log("JM DOXS TRANSLATION BACKEND TEST SUITE");
  console.log("==================================================");

  // 1. Language metadata check
  console.log("Test 1: Verify 10+ supported languages and RTL flags...");
  assert.strictEqual(SUPPORTED_LANGUAGES_META.length >= 10, true);
  
  const expectedCodes = ["en", "ta", "hi", "te", "ml", "kn", "bn", "mr", "ar", "fr"];
  for (const code of expectedCodes) {
    const meta = SUPPORTED_LANGUAGES_META.find((m) => m.code === code);
    assert.ok(meta, `Expected language code '${code}' not found in metadata`);
    assert.ok(meta.name.length > 0, `Missing name for '${code}'`);
    assert.ok(meta.nativeName.length > 0, `Missing nativeName for '${code}'`);
    if (code === "ar") {
      assert.strictEqual(meta.isRtl, true, "Arabic must be flagged as RTL");
    } else {
      assert.strictEqual(meta.isRtl, false, `${code} should not be RTL`);
    }
  }
  console.log("  PASSED: All 10 language metadata records verified.");

  // 2. Language Detection
  console.log("Test 2: Automatic script-based language detection...");
  
  const testSamples: Record<string, string> = {
    ta: "ஜேஎம் டாக்ஸ் ஆவண மொழிபெயர்ப்பு",
    hi: "दस्तावेज़ अनुवाद सेवा",
    te: "పత్రం అనువాద సేవ",
    ml: "ഡോക്യുമെന്റ് പരിഭാഷാ സേവനം",
    kn: "ದಾಖಲೆ ಅನುವಾದ ಸೇವೆ",
    bn: "নথি অনুবাদ পরিষেবা",
    mr: "शासकीय दस्तऐवज आणि अहवाल",
    ar: "ترجمة المستندات الرسمية",
    fr: "Traduction de documents professionnels pour les entreprises",
    en: "JM Doxs secure multi-lingual document translation",
  };

  for (const [expectedCode, text] of Object.entries(testSamples)) {
    const detected = PdfIntelligenceService.detectLanguage(text);
    assert.strictEqual(
      detected.code,
      expectedCode,
      `Language detection mismatch: expected ${expectedCode}, got ${detected.code} for '${text}'`
    );
  }
  console.log("  PASSED: Language detection accurately classified all 10 language scripts.");

  // 3. Translation Privacy Gate & Execution
  console.log("Test 3: Verify Cloud AI consent enforcement and offline fallback...");
  const dummyPdf = Buffer.from(
    `%PDF-1.4\n1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n2 0 obj\n<< /Type /Pages /Kids [3 0 R] /Count 1 >>\nendobj\n3 0 obj\n<< /Type /Page /Parent 2 0 R /Contents 4 0 R >>\nendobj\n4 0 obj\n<< /Length 0 >>\nstream\nendstream\nendobj\nxref\n0 5\n0000000000 65535 f \n0000000009 00000 n \n0000000058 00000 n \n0000000115 00000 n \n0000000187 00000 n \ntrailer\n<< /Size 5 /Root 1 0 R >>\nstartxref\n236\n%%EOF`
  );

  // 3a. Guest user without consent must be rejected when Cloud AI is configured
  let consentBlocked = false;
  try {
    await PdfIntelligenceService.translate("guest-local-user", {
      fileBuffer: dummyPdf,
      fileName: "invoice.pdf",
      targetLanguage: "Tamil",
      sourceLanguage: "en",
      mode: "SELECTED_TEXT",
      selectedText: "JM Doxs invoice and receipt summary.",
    });
  } catch (err: any) {
    if (err.code === "CLOUD_AI_CONSENT_REQUIRED" && err.statusCode === 403) {
      consentBlocked = true;
    }
  }
  assert.strictEqual(consentBlocked, true, "Guest without consent must be blocked from Cloud AI translation");
  console.log("  PASSED: Unconsented translation correctly rejected with CLOUD_AI_CONSENT_REQUIRED (403).");

  // 3b. Offline translation fallback when provider is not configured
  const origIsConfigured = (PdfIntelligenceService as any).AiProviderManager?.isConfigured;
  const { AiProviderManager } = await import("../lib/ai-provider");
  const origConfig = AiProviderManager.isConfigured;
  AiProviderManager.isConfigured = () => false;

  const res = await PdfIntelligenceService.translate("guest-local-user", {
    fileBuffer: dummyPdf,
    fileName: "invoice.pdf",
    targetLanguage: "Tamil",
    sourceLanguage: "en",
    mode: "SELECTED_TEXT",
    selectedText: "JM Doxs invoice and receipt summary.",
  });

  AiProviderManager.isConfigured = origConfig;

  assert.strictEqual(res.targetLanguage, "Tamil");
  assert.strictEqual(res.mode, "SELECTED_TEXT");
  assert.ok(res.translatedText.length > 0, "Translated text should not be empty");
  assert.strictEqual(res.sideBySideEntries.length > 0, true, "Should produce side-by-side entries");
  console.log("  PASSED: Offline fallback translation succeeded without sending data to Cloud AI.");

  console.log("==================================================");
  console.log("ALL TRANSLATION BACKEND TESTS PASSED SUCCESSFULLY");
  console.log("==================================================");
}

runTranslationTests().catch((err) => {
  console.error("Test failed:", err);
  process.exit(1);
});
