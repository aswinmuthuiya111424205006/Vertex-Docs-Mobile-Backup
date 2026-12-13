import assert from "node:assert/strict";
import { updateProfileSchema } from "../schemas/profile.schema";
import { normalizeUserPreferences } from "../services/profile.service";

function run() {
  // 1. updateProfileSchema validates valid phone numbers and rejects invalid ones
  const valid = updateProfileSchema.safeParse({
    fullName: "Jordan Miles",
    phoneNumber: "+1 (415) 555-0142",
    preferences: {
      theme: "dark",
      language: "ta",
      defaultDocumentOpenMode: "reading_mode",
    },
  });
  assert.equal(valid.success, true, "Valid profile update should parse");

  const invalidPhone = updateProfileSchema.safeParse({
    phoneNumber: "not-a-phone!",
  });
  assert.equal(invalidPhone.success, false, "Malformed phone number must fail validation");

  // 2. normalizeUserPreferences enforces Light Mode and merges non-theme preferences cleanly
  const normalizedFromDark = normalizeUserPreferences(
    { theme: "dark", notifications: { push: false, email: true }, autoSync: false },
    { theme: "system", defaultDocumentOpenMode: "external_app" },
    "+91 98765 43210"
  );

  assert.equal(normalizedFromDark.theme, "light", "Theme must always normalize to light");
  assert.equal(normalizedFromDark.notifications.push, false, "Existing push preference must be preserved");
  assert.equal(normalizedFromDark.notifications.email, true, "Existing email preference must be preserved");
  assert.equal(normalizedFromDark.autoSync, false, "Existing autoSync must be preserved");
  assert.equal(normalizedFromDark.defaultDocumentOpenMode, "external_app");
  assert.equal(normalizedFromDark.phoneNumber, "+91 98765 43210");

  // 3. Clearing phone number sets null
  const clearedPhone = normalizeUserPreferences(normalizedFromDark, undefined, "");
  assert.equal(clearedPhone.phoneNumber, null, "Empty phone string clears stored phoneNumber");
  assert.equal(clearedPhone.theme, "light", "Theme stays light");

  console.log("✓ profile-preferences-unit.test.ts passed");
}

run();
