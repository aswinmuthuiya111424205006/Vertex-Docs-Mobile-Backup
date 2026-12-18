import assert from "node:assert/strict";
import { PDFDocument, StandardFonts } from "pdf-lib";
import { AiProviderManager } from "../lib/ai-provider";
import { LayoutTranslationService } from "../services/layout-translation.service";
import { prisma } from "../lib/prisma";

async function createTestPdfBuffer(): Promise<Buffer> {
  const doc = await PDFDocument.create();
  const font = await doc.embedFont(StandardFonts.Helvetica);
  const p1 = doc.addPage([595, 842]);
  p1.drawText("Vertex Docs Architecture Overview", { x: 50, y: 760, size: 16, font });
  p1.drawText("Cloud storage keeps user documents private and encrypted.", {
    x: 50,
    y: 710,
    size: 11,
    font,
  });
  return Buffer.from(await doc.save());
}

async function main() {
  const origIsConfigured = AiProviderManager.isConfigured;
  const origGenerate = AiProviderManager.generateCompletion;

  const user = await prisma.user.create({
    data: {
      email: `layout.trans.${Date.now()}@example.test`,
      fullName: "Layout Test",
      role: "USER",
      isActive: true,
      termsVersion: "v1",
      privacyPolicyVersion: "v1",
      termsAcceptedAt: new Date(),
      privacyNoticeAckAt: new Date(),
    },
  });

  try {
    (AiProviderManager as any).isConfigured = () => true;
    (AiProviderManager as any).generateCompletion = async (prompt: string) => {
      const match = prompt.match(/INPUT BLOCKS:\s*(\[[\s\S]*\])/);
      const blocks = match ? JSON.parse(match[1]) : [];
      const translated = blocks.map((b: any) => ({
        id: b.id,
        translatedText:
          String(b.text).includes("Architecture")
            ? "வெர்டெக்ஸ் டாக்ஸ் கட்டமைப்பு கண்ணோட்டம்"
            : "மேகக்கணி சேமிப்பு பயனர் ஆவணங்களை தனிப்பட்டதாகவும் குறியாக்கம் செய்யப்பட்டதாகவும் வைத்திருக்கிறது.",
      }));
      return {
        text: JSON.stringify({ blocks: translated }),
        model: "mock-test-model",
        tokensUsed: 120,
      };
    };

    const pdfBuf = await createTestPdfBuffer();
    const res = await LayoutTranslationService.translatePdfPreservingLayout(user.id, {
      fileBuffer: pdfBuf,
      fileName: "arch.pdf",
      sourceLanguage: "en",
      targetLanguage: "Tamil",
    });

    assert.equal(res.mode, "LAYOUT_PRESERVED");
    assert.equal(res.validation.pageCountMatch, true);
    assert.equal(res.validation.dimensionsMatch, true);
    assert.equal(res.validation.passed, true);
    assert.ok(res.translatedPdfBase64.length > 100);
    assert.ok(
      res.validation.embeddedFonts.some((f) => f.toLowerCase().includes("tamil")),
      `Expected Tamil font embedded, got: ${res.validation.embeddedFonts.join(", ")}`
    );

    console.log("ALL_LAYOUT_TRANSLATION_BACKEND_TESTS_PASSED");
  } finally {
    (AiProviderManager as any).isConfigured = origIsConfigured;
    (AiProviderManager as any).generateCompletion = origGenerate;
    await prisma.aiJob.deleteMany({ where: { userId: user.id } });
    await prisma.user.delete({ where: { id: user.id } });
    await prisma.$disconnect();
  }
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
