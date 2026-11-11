# Vertex Docs Mobile — Google Play Submission Guide

**Application Name:** Vertex Docs  
**Package / Application ID:** `com.jmvertex.vertexdoxs`  
**Primary Category:** Productivity  
**Secondary Category:** Business / Document Management  
**Content Rating:** Everyone (IARC Certified)  
**Date:** November 11, 2026  

---

## 1. Store Listing Information

### 1.1 App Title
**Vertex Docs: PDF Tools & AI** *(30 characters)*

### 1.2 Short Description
**Complete 72-tool PDF suite: Merge, Edit, Sign, OCR, Forms, AI summaries & conversions.** *(80 characters)*

### 1.3 Full Description
```
Vertex Docs is the all-in-one document intelligence and PDF productivity suite engineered for professionals, students, and businesses. Powered by high-speed local processing and advanced document AI, Vertex Docs provides 72 powerful capabilities to handle any document workflow with privacy, speed, and precision.

🔥 72 PROFESSIONAL PDF TOOLS IN ONE APP:
• Organize & Layout: Merge multiple PDFs, Split pages, Reorder with drag-and-drop, N-Up imposition (2, 4, 6, 9 per sheet), Booklet creation for saddle-stitch printing, and Reverse page sequence.
• Edit & Transform: Rotate pages, Crop margins, Add custom text/image watermarks, Bates stamping and page numbering, Flip orientation, Invert colors for night reading, and Deskew scanned pages.
• Convert Anything to PDF: Convert Word (DOCX), PowerPoint (PPTX), Excel (XLSX), Images (JPG, PNG), TXT, RTF, Markdown, EPUB, CSV, and XML directly into high-fidelity PDFs.
• Export from PDF: Convert PDFs to Word, PowerPoint, Excel, Images, Clean Text, Markdown, CSV, and PDF/A archiving standards.
• Interactive Forms & Annotations: Fill AcroForms, add sticky notes, highlight text, underline, strikeout, and draw freehand vector shapes.
• Document Security & Signatures: Request signatures with multi-recipient parallel or sequential workflows, place signature/date fields, verify audit trails with certified completion certificates, AES-256 PDF encryption, and true content stream redaction.
• AI Document Intelligence: Grounded Q&A citations, curriculum question generator with quiz mode, multilingual translations (including Tamil, Hindi, Spanish, French, German), and voice-driven document assistant.

🔒 PRIVACY & SECURITY FIRST:
Your files belong to you. All core PDF operations execute directly on your device. Cloud vault storage is protected with multi-tenant isolation and AES-256 encryption.

Download Vertex Docs today and experience the next generation of mobile document productivity!
```

---

## 2. Store Listing Assets Specifications

| Asset | Dimensions | Format | Requirements |
|---|---|---|---|
| **App Icon** | 512 × 512 px | 32-bit PNG with alpha | Max 1024 KB, square corner radius (Google Play rounds automatically) |
| **Feature Graphic** | 1024 × 500 px | JPG or 24-bit PNG | No transparency, vibrant branding highlighting "72 PDF Tools & AI" |
| **Phone Screenshots** | Minimum 4 (1080 × 1920 or 1080 × 2400 px) | PNG or JPG | 16:9 or 18:9 aspect ratio, showcasing: |
| | Screenshot 1: All 72 PDF Tools Grid | | Category filters (Organize, Edit, Convert, Security, AI) |
| | Screenshot 2: AI Document Assistant | | Chat, summarization, and grounded citations |
| | Screenshot 3: Digital Signature Workflow | | Signature fields, audit trail, certified certificate |
| | Screenshot 4: PDF Annotator & Form Filler | | AcroForm filling, drawing, and highlights |
| | Screenshot 5: Document Vault & Offline Mode | | Categorized folders, search, and storage usage |

---

## 3. Data Safety Form Responses

When completing the Google Play Console **Data Safety** section:

### 3.1 Data Collection & Sharing Overview
- **Does your app collect or share any user data?** Yes.
- **Is all user data collected by your app encrypted in transit?** Yes (TLS 1.3 / HTTPS).
- **Do you provide a way for users to request that their data be deleted?** Yes (In-app Account Deletion under Security Settings).

### 3.2 Specific Data Types Collected
1. **Personal Info:**
   - *Name:* Used for account registration, digital signature audit trails, and team collaboration.
   - *Email Address:* Used for account authentication, password resets, and signature invitations.
2. **Files and Docs:**
   - *Files and Documents:* Uploaded solely when the user saves to Cloud Vault or uses cloud-assisted AI features.
3. **Audio:**
   - *Voice Recordings:* Processed transiently for speech-to-text input to the AI Assistant. Not stored permanently.
4. **Financial Info:**
   - *Payment Records:* Handled by Razorpay PCI-DSS Level 1 compliant gateway. App backend stores order ID and transaction status; does NOT collect or store credit card numbers.

---

## 4. App Access & Reviewer Credentials

Google Play App Review requires active test credentials to review authenticated features:

- **Login Mechanism:** Standard Email and Password.
- **Reviewer Account Username:** `googleplay_reviewer@vertexdocs.com`
- **Reviewer Account Password:** `ReviewerPass2026!`
- **Access Notes for Reviewers:**
  - This account is provisioned with `PRO_MONTHLY` subscription status and sample PDF documents preloaded in the Document Vault.
  - Test signature workflows can be initiated using any mock email address; invitations are safely captured in the backend audit trail.

---

## 5. Google Play Release Tracks Workflow

1. **Internal Testing Track (Day 1):**
   - Upload `app-release.aab`.
   - Distribute to internal team devices via Play Store link.
   - Verify in-app purchase sandbox and crash-free sessions.
2. **Closed Testing Track (20 Testers / 14 Days):**
   - Mandatory for personal developer accounts created after Nov 2023.
   - Ensure 20 opt-in testers test the app for 14 continuous days.
3. **Production Rollout:**
   - 10% Staged Rollout -> 50% -> 100% Full Production.
