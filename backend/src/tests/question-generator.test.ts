import assert from "node:assert/strict";
import { AiProviderManager } from "../lib/ai-provider";
import { QuestionGeneratorService } from "../services/question-generator.service";
import { prisma } from "../lib/prisma";

async function main() {
  const origIsConfigured = AiProviderManager.isConfigured;
  const origGenerate = AiProviderManager.generateCompletion;

  // 1. Phase 1 Cleaning test on U19 MA 203 MODULE 5 DIOPHANTINE pages
  const rawPages = [
    {
      pageNumber: 1,
      text: "U19 MA 203 MODULE 5 DIOPHANTINE\nPage 1\nLinear Diophantine Equations\nA linear Diophantine equation in two variables has the form\nax + by = c, where a, b, c are integers.\nTheorem: ax + by = c has integer solutions if and only if gcd(a, b) divides c.\nDepartment of Mathematics - Internal Notes",
    },
    {
      pageNumber: 2,
      text: "U19 MA 203 MODULE 5 DIOPHANTINE\n- 2 -\nFinding Particular and General Solutions\nIf (x0, y0) is one solution to ax + by = c, then all integer solutions\nare given by x = x0 + (b/d)t and y = y0 - (a/d)t where d = gcd(a, b).\nDepartment of Mathematics - Internal Notes",
    },
    {
      pageNumber: 3,
      text: "U19 MA 203 MODULE 5 DIOPHANTINE\n3\nLinear Congruences\nThe congruence ax ≡ b (mod m) is equivalent to the Diophantine equation ax - my = b.\nDepartment of Mathematics - Internal Notes",
    },
  ];

  const cleaned = QuestionGeneratorService.cleanExtractedPages(rawPages);
  assert.equal(cleaned.length, 3);
  assert.ok(!cleaned[0].cleanedText.includes("Department of Mathematics"), "Repeated footer must be stripped");
  assert.ok(!cleaned[1].cleanedText.includes("- 2 -"), "Standalone page number must be stripped");
  assert.ok(cleaned[0].cleanedText.includes("ax + by = c"), "Math formula must be preserved");
  assert.equal(cleaned[0].hasMathOrFormulas, true);

  // 2. Phase 2-4 AI Generation + Quality Control (rejects placeholder/ungrounded, retries cleanly)
  const user = await prisma.user.create({
    data: {
      email: `qgen.diophantine.${Date.now()}@example.test`,
      fullName: "QGen Test",
      role: "USER",
      isActive: true,
      termsVersion: "v1",
      privacyPolicyVersion: "v1",
      termsAcceptedAt: new Date(),
      privacyNoticeAckAt: new Date(),
    },
  });

  try {
    let callNum = 0;
    (AiProviderManager as any).isConfigured = () => true;
    (AiProviderManager as any).generateCompletion = async () => {
      callNum++;
      if (callNum === 1) {
        // Attempt 1: 1 valid Diophantine question + 1 invalid placeholder question
        return {
          text: JSON.stringify({
            questions: [
              {
                id: "q1",
                question: "When does the linear Diophantine equation ax + by = c admit integer solutions?",
                type: "MCQ",
                difficulty: "MEDIUM",
                topic: "Linear Diophantine Equations",
                options: [
                  "If and only if gcd(a, b) divides c",
                  "Only when a and b are prime numbers",
                  "Whenever c is equal to zero",
                  "Only if a + b divides c",
                ],
                correctAnswer: "If and only if gcd(a, b) divides c",
                explanation: "By the theorem on page 1, ax + by = c has integer solutions iff gcd(a, b) | c.",
                pageReference: 1,
                groundedSnippet: "Theorem: ax + by = c has integer solutions if and only if gcd(a, b) divides c.",
              },
              {
                id: "q_bad",
                question: "What is the title of the document?",
                type: "MCQ",
                difficulty: "EASY",
                topic: "Title",
                options: [
                  "U19 MA 203",
                  "This condition is deprecated in the primary document specifications.",
                  "Applies exclusively to auxiliary system modules not active here.",
                  "Document analysis explicitly negates this procedural claim.",
                ],
                correctAnswer: "U19 MA 203",
                explanation: "Bad placeholder question.",
                pageReference: 1,
                groundedSnippet: "U19 MA 203",
              },
            ],
          }),
          model: "mock-test",
          tokensUsed: 100,
        };
      }
      // Attempt 2: regeneration returns a valid congruence True/False question
      return {
        text: JSON.stringify({
          questions: [
            {
              id: "q2",
              question: "The linear congruence ax ≡ b (mod m) is equivalent to the Diophantine equation ax - my = b.",
              type: "TRUE_FALSE",
              difficulty: "MEDIUM",
              topic: "Linear Congruences",
              options: ["True", "False"],
              correctAnswer: "True",
              explanation: "Page 3 explicitly establishes that ax ≡ b (mod m) translates to ax - my = b for integer y.",
              pageReference: 3,
              groundedSnippet: "The congruence ax ≡ b (mod m) is equivalent to the Diophantine equation ax - my = b.",
            },
          ],
        }),
        model: "mock-test",
        tokensUsed: 90,
      };
    };

    const result = await QuestionGeneratorService.generateQuestions(user.id, {
      fileName: "U19 MA 203 MODULE 5 DIOPHANTINE.pdf",
      preExtractedPages: rawPages,
      questionTypes: ["MCQ", "TRUE_FALSE"],
      difficulty: "MEDIUM",
      count: 2,
    });

    assert.equal(result.questions.length, 2);
    assert.equal(result.validation.rejectedCount, 1);
    assert.equal(result.validation.regeneratedCount, 1);
    assert.ok(result.questions[0].question.includes("Diophantine"));
    assert.ok(result.questions[1].question.includes("congruence"));

    // 3. Phase 8 Export PDF & DOCX variants
    const pdfExport = await QuestionGeneratorService.exportQuestions({
      documentTitle: "U19 MA 203 MODULE 5 DIOPHANTINE.pdf",
      questions: result.questions,
      format: "PDF",
      variant: "ANSWER_KEY_ONLY",
    });
    assert.ok(pdfExport.buffer.subarray(0, 5).toString("ascii").startsWith("%PDF-"));

    const docxExport = await QuestionGeneratorService.exportQuestions({
      documentTitle: "U19 MA 203 MODULE 5 DIOPHANTINE.pdf",
      questions: result.questions,
      format: "DOCX",
      variant: "QUESTIONS_ONLY",
    });
    assert.ok(docxExport.buffer.subarray(0, 2).toString("ascii") === "PK");

    console.log("ALL_QUESTION_GENERATOR_TESTS_PASSED");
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
