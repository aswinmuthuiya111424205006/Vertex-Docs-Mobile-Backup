function escapeHtml(value: unknown): string {
  return String(value ?? "")
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;");
}

export function renderSignaturePortalHtml(
  context: any,
  token: string,
  nonce: string
): string {
  const rec = context.recipient || {};
  const isCompleted = context.status === "COMPLETED";
  const isSigned = rec.status === "SIGNED";
  const otpGateActive =
    Boolean(context.requireOtpVerification) && !Boolean(context.otpVerified);

  const originalInlineUrl = `/api/signature-requests/${encodeURIComponent(
    context.requestId
  )}/download?type=original&token=${encodeURIComponent(token)}&inline=1`;
  const originalDownloadUrl = `/api/signature-requests/${encodeURIComponent(
    context.requestId
  )}/download?type=original&token=${encodeURIComponent(token)}`;
  const completedDownloadUrl = `/api/signature-requests/${encodeURIComponent(
    context.requestId
  )}/download?type=completed&token=${encodeURIComponent(token)}`;

  const fields = Array.isArray(context.fields) ? context.fields : [];
  const otherFieldsHtml = fields
    .filter(
      (f: any) =>
        f.fieldType !== "SIGNATURE" && f.fieldType !== "INITIALS"
    )
    .map((f: any) => {
      const defVal =
        f.fieldType === "NAME"
          ? rec.name || ""
          : f.fieldType === "DATE"
          ? new Date().toISOString().split("T")[0]
          : "";
      return `<div class="field-group">
        <label class="label" for="fld_${escapeHtml(f.id)}">${escapeHtml(
        f.fieldType
      )} (Page ${Number(f.pageIndex || 0) + 1})${
        f.isRequired ? " *" : ""
      }</label>
        <input id="fld_${escapeHtml(
          f.id
        )}" class="input" data-field-id="${escapeHtml(
        f.id
      )}" value="${escapeHtml(defVal)}" ${
        f.isRequired ? "required" : ""
      } placeholder="Enter ${escapeHtml(f.fieldType.toLowerCase())}" />
      </div>`;
    })
    .join("");

  const signersHtml = (context.allRecipients || [])
    .map(
      (r: any) =>
        `<span class="chip">${Number(r.orderIndex || 0) + 1}. ${escapeHtml(
          r.name
        )} (${escapeHtml(r.status)})</span>`
    )
    .join("");

  const fieldMetaJson = JSON.stringify(
    fields.map((f: any) => ({
      id: f.id,
      fieldType: f.fieldType,
      isRequired: Boolean(f.isRequired),
    }))
  );

  return `<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>Vertex Docs - Review &amp; Sign: ${escapeHtml(context.title)}</title>
  <style nonce="${escapeHtml(nonce)}">
    * { box-sizing: border-box; }
    body { margin: 0; font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif; background: #f8fafc; color: #0f172a; padding: 20px 14px 48px; }
    .container { max-width: 780px; margin: 0 auto; background: #fff; border: 1px solid #e2e8f0; border-radius: 14px; padding: 24px; box-shadow: 0 8px 28px rgba(15,23,42,0.06); }
    .brand { color: #4f46e5; font-size: 13px; font-weight: 800; letter-spacing: 0.04em; text-transform: uppercase; margin-bottom: 6px; }
    h1 { margin: 0 0 8px; font-size: 22px; color: #0f172a; }
    .meta { color: #475569; font-size: 13px; margin: 4px 0; }
    .hash { font-family: monospace; font-size: 11px; color: #64748b; word-break: break-all; background: #f1f5f9; padding: 6px 8px; border-radius: 6px; margin-top: 8px; }
    .msg { background: #eef2ff; border: 1px solid #c7d2fe; border-radius: 8px; padding: 12px; color: #312e81; font-size: 13px; margin: 14px 0; }
    .chips { display: flex; flex-wrap: wrap; gap: 6px; margin: 10px 0 16px; }
    .chip { background: #f1f5f9; border: 1px solid #e2e8f0; border-radius: 999px; padding: 4px 10px; font-size: 12px; color: #334155; }
    .pdf-frame { width: 100%; height: 420px; border: 1px solid #cbd5e1; border-radius: 10px; background: #f1f5f9; }
    .section { border-top: 1px solid #e2e8f0; margin-top: 20px; padding-top: 18px; }
    .label { display: block; font-size: 13px; font-weight: 700; margin-bottom: 6px; color: #1e293b; }
    .input { width: 100%; padding: 10px 12px; border: 1px solid #cbd5e1; border-radius: 8px; font-size: 14px; }
    .field-group { margin-bottom: 12px; }
    .tabs { display: flex; gap: 8px; margin-bottom: 10px; }
    .tab-btn { padding: 8px 14px; border: 1px solid #cbd5e1; background: #f8fafc; border-radius: 8px; cursor: pointer; font-weight: 600; font-size: 13px; color: #334155; }
    .tab-btn.active { background: #4f46e5; color: #fff; border-color: #4f46e5; }
    canvas#drawCanvas { width: 100%; height: 150px; border: 1.5px dashed #94a3b8; border-radius: 10px; background: #ffffff; touch-action: none; cursor: crosshair; display: block; }
    .consent { display: flex; align-items: flex-start; gap: 10px; background: #f8fafc; border: 1px solid #cbd5e1; border-radius: 10px; padding: 12px; margin: 16px 0; font-size: 12.5px; color: #334155; }
    .btn { display: inline-block; padding: 11px 18px; border-radius: 8px; border: none; font-weight: 700; font-size: 14px; cursor: pointer; text-decoration: none; }
    .btn-primary { background: #4f46e5; color: #fff; }
    .btn-secondary { background: #e2e8f0; color: #1e293b; }
    .btn-danger { background: #ef4444; color: #fff; }
    .btn-success { background: #10b981; color: #fff; }
    .actions { display: flex; flex-wrap: wrap; gap: 10px; margin-top: 12px; }
    .banner-ok { background: #ecfdf5; border: 1px solid #a7f3d0; color: #065f46; padding: 14px; border-radius: 10px; margin-top: 16px; }
    .banner-warn { background: #fffbeb; border: 1px solid #fde68a; color: #92400e; padding: 14px; border-radius: 10px; margin-top: 16px; }
    .status-box { margin-top: 14px; font-size: 13px; font-weight: 600; }
    .hidden { display: none; }
  </style>
</head>
<body>
  <div class="container">
    <div class="brand">Vertex Docs Signatures</div>
    <h1>${escapeHtml(context.title)}</h1>
    <p class="meta">Recipient: <strong>${escapeHtml(rec.name)}</strong> (${escapeHtml(
    rec.email
  )}) &bull; Order: ${escapeHtml(context.signingOrder)} &bull; Status: ${escapeHtml(
    context.status
  )}</p>
    <p class="meta">Sender: ${escapeHtml(
      context.senderName
    )} &bull; Document v${Number(context.documentVersion || 1)}</p>
    ${
      context.originalSha256
        ? `<div class="hash">Original Document SHA-256: ${escapeHtml(
            context.originalSha256
          )}</div>`
        : ""
    }
    <div class="chips">${signersHtml}</div>
    ${
      context.message
        ? `<div class="msg"><strong>Sender Note:</strong> ${escapeHtml(
            context.message
          )}</div>`
        : ""
    }
    <p class="meta">${escapeHtml(context.instructions || "")}</p>

    ${
      isSigned
        ? `<div class="banner-ok">
            <strong>Your electronic signature has been recorded.</strong>
            <p style="margin:6px 0 12px;">${
              isCompleted
                ? "All recipients have finished signing. You can download your completed PDF copy with audit trail below."
                : "Waiting for remaining recipient(s) to finish signing before the final completed PDF is generated."
            }</p>
            <a class="btn btn-success" href="${
              isCompleted ? completedDownloadUrl : originalDownloadUrl
            }">${
            isCompleted ? "Download Completed Signed PDF" : "Download Original PDF"
          }</a>
          </div>`
        : otpGateActive
        ? `<div class="section banner-warn">
            <strong>Identity Verification Required</strong>
            <p style="margin:6px 0 12px;">This document requires a 6-digit verification passcode sent to ${escapeHtml(
              rec.email
            )} before viewing or signing.</p>
            <div class="actions" style="margin-bottom:12px;">
              <button type="button" id="sendOtpBtn" class="btn btn-primary">Send Verification Code</button>
            </div>
            <div class="field-group">
              <label class="label" for="otpInput">6-Digit Passcode</label>
              <input id="otpInput" class="input" maxlength="6" placeholder="123456" />
            </div>
            <button type="button" id="verifyOtpBtn" class="btn btn-success">Verify Passcode &amp; Unlock Document</button>
          </div>`
        : `<div class="section">
            <div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:8px;">
              <span class="label" style="margin:0;">Document Preview</span>
              <a class="btn btn-secondary" style="padding:6px 12px;font-size:12px;" href="${originalDownloadUrl}" target="_blank" rel="noopener">Open / Download PDF</a>
            </div>
            <iframe class="pdf-frame" src="${originalInlineUrl}" title="PDF Preview"></iframe>
          </div>

          <div class="section">
            <h3 style="margin:0 0 12px;font-size:16px;">Complete Your Assigned Signature</h3>
            ${otherFieldsHtml}
            <div class="tabs">
              <button type="button" id="tabDraw" class="tab-btn active">Draw Signature</button>
              <button type="button" id="tabType" class="tab-btn">Type Signature</button>
            </div>
            <div id="drawPanel">
              <canvas id="drawCanvas" width="680" height="150"></canvas>
              <div style="text-align:right;margin-top:6px;">
                <button type="button" id="clearCanvasBtn" class="btn btn-secondary" style="padding:6px 12px;font-size:12px;">Clear Pad</button>
              </div>
            </div>
            <div id="typePanel" class="hidden field-group">
              <label class="label" for="sigName">Full Legal Name</label>
              <input id="sigName" class="input" value="${escapeHtml(
                rec.name || ""
              )}" placeholder="Type your full name" />
            </div>

            <label class="consent">
              <input type="checkbox" id="consentCheck" />
              <span>I agree to execute this document electronically, have reviewed the PDF above, and acknowledge that Vertex Docs records my IP address, timestamp, and a tamper-evident SHA-256 audit trail (electronic signature, not a CA/PKI certificate signature).</span>
            </label>

            <div class="actions">
              <button type="button" id="submitBtn" class="btn btn-primary">Sign &amp; Complete Document</button>
              <button type="button" id="declineBtn" class="btn btn-danger">Decline to Sign</button>
            </div>
          </div>`
    }

    <div id="result" class="status-box"></div>
  </div>

  <script nonce="${escapeHtml(nonce)}">
    const token = ${JSON.stringify(token)};
    const fieldsMeta = ${fieldMetaJson};
    const resultEl = document.getElementById('result');
    let sigMode = 'draw';
    let hasDrawn = false;

    const canvas = document.getElementById('drawCanvas');
    const ctx = canvas ? canvas.getContext('2d') : null;
    if (canvas && ctx) {
      let drawing = false;
      const getPos = (e) => {
        const rect = canvas.getBoundingClientRect();
        const scaleX = canvas.width / rect.width;
        const scaleY = canvas.height / rect.height;
        const clientX = e.touches ? e.touches[0].clientX : e.clientX;
        const clientY = e.touches ? e.touches[0].clientY : e.clientY;
        return { x: (clientX - rect.left) * scaleX, y: (clientY - rect.top) * scaleY };
      };
      const start = (e) => {
        e.preventDefault();
        drawing = true;
        hasDrawn = true;
        const p = getPos(e);
        ctx.beginPath();
        ctx.moveTo(p.x, p.y);
      };
      const move = (e) => {
        if (!drawing) return;
        e.preventDefault();
        const p = getPos(e);
        ctx.strokeStyle = '#0f172a';
        ctx.lineWidth = 3;
        ctx.lineCap = 'round';
        ctx.lineJoin = 'round';
        ctx.lineTo(p.x, p.y);
        ctx.stroke();
      };
      const end = () => { drawing = false; };
      canvas.addEventListener('pointerdown', start);
      canvas.addEventListener('pointermove', move);
      window.addEventListener('pointerup', end);
    }

    const tabDraw = document.getElementById('tabDraw');
    const tabType = document.getElementById('tabType');
    const drawPanel = document.getElementById('drawPanel');
    const typePanel = document.getElementById('typePanel');
    if (tabDraw && tabType) {
      tabDraw.onclick = () => {
        sigMode = 'draw';
        tabDraw.classList.add('active');
        tabType.classList.remove('active');
        drawPanel.classList.remove('hidden');
        typePanel.classList.add('hidden');
      };
      tabType.onclick = () => {
        sigMode = 'type';
        tabType.classList.add('active');
        tabDraw.classList.remove('active');
        typePanel.classList.remove('hidden');
        drawPanel.classList.add('hidden');
      };
    }

    const clearBtn = document.getElementById('clearCanvasBtn');
    if (clearBtn && canvas && ctx) {
      clearBtn.onclick = () => {
        ctx.clearRect(0, 0, canvas.width, canvas.height);
        hasDrawn = false;
      };
    }

    const sendOtpBtn = document.getElementById('sendOtpBtn');
    if (sendOtpBtn) {
      sendOtpBtn.onclick = async () => {
        resultEl.textContent = 'Sending verification code...';
        const res = await fetch('/api/signature-requests/sign/' + encodeURIComponent(token) + '/otp/request', { method: 'POST' });
        const json = await res.json();
        resultEl.textContent = res.ok ? ('Verification code sent to ' + (json.data?.maskedEmail || 'your email') + '.') : (json.message || 'Could not send code.');
      };
    }

    const verifyOtpBtn = document.getElementById('verifyOtpBtn');
    if (verifyOtpBtn) {
      verifyOtpBtn.onclick = async () => {
        const otpCode = document.getElementById('otpInput').value.trim();
        const res = await fetch('/api/signature-requests/sign/' + encodeURIComponent(token) + '/otp/verify', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ otpCode })
        });
        const json = await res.json();
        resultEl.textContent = res.ok ? 'Verified! Unlocking document...' : (json.message || 'Invalid verification code.');
        if (res.ok) setTimeout(() => location.reload(), 500);
      };
    }

    const submitBtn = document.getElementById('submitBtn');
    if (submitBtn) {
      submitBtn.onclick = async () => {
        const consentChecked = document.getElementById('consentCheck')?.checked;
        if (!consentChecked) {
          alert('Please accept electronic signing consent first.');
          return;
        }

        let signatureData = '';
        if (sigMode === 'draw') {
          if (!hasDrawn) {
            alert('Please draw your signature or switch to Type Signature.');
            return;
          }
          signatureData = canvas.toDataURL('image/png');
        } else {
          const typed = document.getElementById('sigName').value.trim();
          if (!typed) { alert('Please enter your full name.'); return; }
          const tCanvas = document.createElement('canvas');
          tCanvas.width = 480; tCanvas.height = 120;
          const tCtx = tCanvas.getContext('2d');
          tCtx.fillStyle = '#0f172a';
          tCtx.font = 'italic 34px Georgia, serif';
          tCtx.fillText(typed, 20, 74);
          signatureData = tCanvas.toDataURL('image/png');
        }

        const fieldValues = fieldsMeta.map((f) => {
          if (f.fieldType === 'SIGNATURE' || f.fieldType === 'INITIALS') {
            return { fieldId: f.id, value: signatureData };
          }
          const el = document.querySelector('[data-field-id="' + f.id + '"]');
          return { fieldId: f.id, value: el ? el.value.trim() : '' };
        });

        submitBtn.disabled = true;
        resultEl.textContent = 'Submitting signature...';
        const res = await fetch('/api/signature-requests/sign/' + encodeURIComponent(token), {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({
            signatureData,
            signatureBase64: signatureData,
            fieldValues,
            fieldsData: fieldValues,
            consentAccepted: true
          })
        });
        const json = await res.json();
        submitBtn.disabled = false;
        resultEl.textContent = res.ok ? 'Document signed successfully!' : (json.message || 'Signing failed.');
        if (res.ok) setTimeout(() => location.reload(), 700);
      };
    }

    const declineBtn = document.getElementById('declineBtn');
    if (declineBtn) {
      declineBtn.onclick = async () => {
        const reason = prompt('Reason for declining to sign:');
        if (reason === null) return;
        const res = await fetch('/api/signature-requests/sign/' + encodeURIComponent(token) + '/decline', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ reason: reason || 'Declined by recipient' })
        });
        const json = await res.json();
        resultEl.textContent = res.ok ? 'Request declined.' : (json.message || 'Decline failed.');
        if (res.ok) setTimeout(() => location.reload(), 700);
      };
    }
  </script>
</body>
</html>`;
}
