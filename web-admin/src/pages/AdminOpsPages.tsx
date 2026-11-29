import React, { useEffect, useState } from "react";
import { apiRequest } from "../api/client";
import { useAuth } from "../context/AuthContext";
import { useTheme } from "../context/ThemeContext";
import {
  ConfirmModal,
  EmptyState,
  ErrorBanner,
  LoadingSkeleton,
  StatusBadge,
  SuccessBanner,
} from "../components/UiPrimitives";

export const NotificationsPage: React.FC = () => {
  const { hasPermission } = useAuth();
  const canManage = hasPermission("NOTIFICATIONS_MANAGE");
  const [items, setItems] = useState<any[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [feedback, setFeedback] = useState<string | null>(null);

  const [title, setTitle] = useState("");
  const [message, setMessage] = useState("");
  const [category, setCategory] = useState("GENERAL");
  const [severity, setSeverity] = useState("INFO");
  const [publishConfirm, setPublishConfirm] = useState<string | null>(null);

  const load = async () => {
    setLoading(true);
    setError(null);
    try {
      const res = await apiRequest("/admin/notifications");
      setItems(res.data.items || []);
    } catch (err: any) {
      setError(err?.message || "Failed to load notifications");
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    void load();
  }, []);

  const createDraft = async (e: React.FormEvent) => {
    e.preventDefault();
    setError(null);
    try {
      await apiRequest("/admin/notifications", {
        method: "POST",
        body: JSON.stringify({ title, message, category, severity, status: "DRAFT" }),
      });
      setTitle("");
      setMessage("");
      setFeedback("Announcement draft created.");
      await load();
    } catch (err: any) {
      setError(err?.message || "Failed to create announcement");
    }
  };

  const publishNow = async () => {
    if (!publishConfirm) return;
    try {
      await apiRequest(`/admin/notifications/${publishConfirm}/publish`, { method: "POST" });
      setFeedback("Announcement published to active users.");
      setPublishConfirm(null);
      await load();
    } catch (err: any) {
      setError(err?.message || "Failed to publish");
      setPublishConfirm(null);
    }
  };

  return (
    <div className="space-y-6">
      {feedback && <SuccessBanner message={feedback} />}
      {error && <ErrorBanner message={error} />}

      {canManage && (
        <form
          onSubmit={createDraft}
          className="rounded-xl border p-4 space-y-3"
          style={{ backgroundColor: "var(--bg-card)", borderColor: "var(--border-color)" }}
        >
          <h3 className="text-sm font-semibold">Create Announcement</h3>
          <div className="grid grid-cols-1 md:grid-cols-3 gap-3">
            <input
              required
              value={title}
              onChange={(e) => setTitle(e.target.value)}
              placeholder="Announcement title"
              className="px-3 py-2 rounded-xl border text-sm"
              style={{ backgroundColor: "var(--bg-secondary)", borderColor: "var(--border-color)", color: "var(--text-main)" }}
            />
            <select
              value={category}
              onChange={(e) => setCategory(e.target.value)}
              className="px-3 py-2 rounded-xl border text-sm"
              style={{ backgroundColor: "var(--bg-secondary)", borderColor: "var(--border-color)", color: "var(--text-main)" }}
            >
              <option value="GENERAL">GENERAL</option>
              <option value="MAINTENANCE">MAINTENANCE</option>
              <option value="FEATURE">FEATURE</option>
              <option value="SECURITY">SECURITY</option>
            </select>
            <select
              value={severity}
              onChange={(e) => setSeverity(e.target.value)}
              className="px-3 py-2 rounded-xl border text-sm"
              style={{ backgroundColor: "var(--bg-secondary)", borderColor: "var(--border-color)", color: "var(--text-main)" }}
            >
              <option value="INFO">INFO</option>
              <option value="WARNING">WARNING</option>
              <option value="CRITICAL">CRITICAL</option>
            </select>
          </div>
          <textarea
            required
            rows={2}
            value={message}
            onChange={(e) => setMessage(e.target.value)}
            placeholder="Announcement message..."
            className="w-full px-3 py-2 rounded-xl border text-sm"
            style={{ backgroundColor: "var(--bg-secondary)", borderColor: "var(--border-color)", color: "var(--text-main)" }}
          />
          <button
            type="submit"
            className="px-4 py-2 rounded-xl text-sm font-semibold"
            style={{ backgroundColor: "var(--primary)", color: "#00130E" }}
          >
            Save Draft
          </button>
        </form>
      )}

      {loading ? (
        <LoadingSkeleton rows={4} />
      ) : items.length === 0 ? (
        <EmptyState title="No announcements yet" />
      ) : (
        <div className="space-y-3">
          {items.map((a) => (
            <div
              key={a.id}
              className="rounded-xl border p-4 flex flex-wrap justify-between gap-3"
              style={{ backgroundColor: "var(--bg-card)", borderColor: "var(--border-color)" }}
            >
              <div>
                <div className="flex items-center gap-2">
                  <span className="font-semibold">{a.title}</span>
                  <StatusBadge status={a.status} />
                  <StatusBadge status={a.severity} />
                </div>
                <p className="text-sm mt-1" style={{ color: "var(--text-secondary)" }}>
                  {a.message}
                </p>
                <p className="text-xs mt-1" style={{ color: "var(--text-secondary)" }}>
                  Deliveries: {a.deliveryCount} • Created: {new Date(a.createdAt).toLocaleString()}
                </p>
              </div>
              {canManage && a.status !== "PUBLISHED" && (
                <button
                  onClick={() => setPublishConfirm(a.id)}
                  className="px-3 py-1.5 rounded-lg text-xs font-semibold self-start"
                  style={{ backgroundColor: "var(--primary)", color: "#00130E" }}
                >
                  Publish Now
                </button>
              )}
            </div>
          ))}
        </div>
      )}

      <ConfirmModal
        open={Boolean(publishConfirm)}
        title="Publish Announcement"
        description="This will publish the announcement to all active JM Vertex Docs users."
        confirmLabel="Publish"
        onConfirm={() => void publishNow()}
        onCancel={() => setPublishConfirm(null)}
      />
    </div>
  );
};

export const SupportPage: React.FC = () => {
  const { hasPermission } = useAuth();
  const canManage = hasPermission("SUPPORT_MANAGE");
  const [items, setItems] = useState<any[]>([]);
  const [selected, setSelected] = useState<any>(null);
  const [replyText, setReplyText] = useState("");
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  const load = async () => {
    setLoading(true);
    try {
      const res = await apiRequest("/admin/support");
      setItems(res.data.items || []);
    } catch (err: any) {
      setError(err?.message || "Failed to load support tickets");
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    void load();
  }, []);

  const openTicket = async (id: string) => {
    const res = await apiRequest(`/admin/support/${id}`);
    setSelected(res.data);
  };

  const sendReply = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!selected || !replyText.trim()) return;
    await apiRequest(`/admin/support/${selected.id}/reply`, {
      method: "POST",
      body: JSON.stringify({ message: replyText.trim() }),
    });
    setReplyText("");
    await openTicket(selected.id);
    await load();
  };

  if (loading) return <LoadingSkeleton rows={4} />;
  if (error) return <ErrorBanner message={error} />;

  return (
    <div className="grid grid-cols-1 lg:grid-cols-2 gap-6">
      <div className="space-y-3">
        {items.length === 0 ? (
          <EmptyState title="No support tickets found" />
        ) : (
          items.map((t) => (
            <button
              key={t.id}
              onClick={() => void openTicket(t.id)}
              className="w-full text-left rounded-xl border p-4 block"
              style={{ backgroundColor: "var(--bg-card)", borderColor: "var(--border-color)" }}
            >
              <div className="flex justify-between items-center gap-2">
                <span className="font-semibold text-sm">{t.subject}</span>
                <StatusBadge status={t.status} />
              </div>
              <div className="text-xs mt-1" style={{ color: "var(--text-secondary)" }}>
                {t.userEmail} • {t.category} • Priority: {t.priority}
              </div>
            </button>
          ))
        )}
      </div>

      <div
        className="rounded-xl border p-4"
        style={{ backgroundColor: "var(--bg-card)", borderColor: "var(--border-color)" }}
      >
        {!selected ? (
          <EmptyState title="Select a ticket to view conversation" />
        ) : (
          <div className="space-y-4">
            <div className="flex justify-between items-center">
              <h3 className="font-bold">{selected.subject}</h3>
              {canManage && (
                <select
                  value={selected.status}
                  onChange={async (e) => {
                    await apiRequest(`/admin/support/${selected.id}`, {
                      method: "PATCH",
                      body: JSON.stringify({ status: e.target.value }),
                    });
                    await openTicket(selected.id);
                    await load();
                  }}
                  className="px-2 py-1 rounded-lg border text-xs"
                  style={{ backgroundColor: "var(--bg-secondary)", borderColor: "var(--border-color)", color: "var(--text-main)" }}
                >
                  <option value="OPEN">OPEN</option>
                  <option value="IN_PROGRESS">IN_PROGRESS</option>
                  <option value="RESOLVED">RESOLVED</option>
                  <option value="CLOSED">CLOSED</option>
                </select>
              )}
            </div>
            <div className="space-y-2 max-h-72 overflow-y-auto">
              {(selected.messages || []).map((m: any) => (
                <div
                  key={m.id}
                  className="rounded-lg p-3 text-sm border"
                  style={{ backgroundColor: "var(--bg-secondary)", borderColor: "var(--border-color)" }}
                >
                  <div className="text-xs font-semibold mb-1" style={{ color: "var(--primary)" }}>
                    {m.senderRole} • {new Date(m.createdAt).toLocaleString()}
                  </div>
                  <div>{m.message}</div>
                </div>
              ))}
            </div>
            {canManage && (
              <form onSubmit={sendReply} className="flex gap-2">
                <input
                  value={replyText}
                  onChange={(e) => setReplyText(e.target.value)}
                  placeholder="Write a reply..."
                  className="flex-1 px-3 py-2 rounded-xl border text-sm"
                  style={{ backgroundColor: "var(--bg-secondary)", borderColor: "var(--border-color)", color: "var(--text-main)" }}
                />
                <button
                  type="submit"
                  className="px-4 py-2 rounded-xl text-sm font-semibold"
                  style={{ backgroundColor: "var(--primary)", color: "#00130E" }}
                >
                  Reply
                </button>
              </form>
            )}
          </div>
        )}
      </div>
    </div>
  );
};

export const RolesPage: React.FC = () => {
  const [data, setData] = useState<any>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    void (async () => {
      try {
        const res = await apiRequest("/admin/roles");
        setData(res.data);
      } catch (err: any) {
        setError(err?.message || "Failed to load roles matrix");
      } finally {
        setLoading(false);
      }
    })();
  }, []);

  if (loading) return <LoadingSkeleton rows={4} />;
  if (error) return <ErrorBanner message={error} />;

  return (
    <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
      {(data?.roles || []).map((r: any) => (
        <div
          key={r.role}
          className="rounded-xl border p-4 space-y-2"
          style={{ backgroundColor: "var(--bg-card)", borderColor: "var(--border-color)" }}
        >
          <div className="font-bold" style={{ color: "var(--primary)" }}>
            {r.label} ({r.role})
          </div>
          <p className="text-xs" style={{ color: "var(--text-secondary)" }}>
            {r.description}
          </p>
          <div className="flex flex-wrap gap-1.5 pt-2">
            {(r.permissions || []).map((p: string) => (
              <span
                key={p}
                className="text-[11px] font-mono px-2 py-0.5 rounded border"
                style={{ borderColor: "var(--border-color)", color: "var(--text-main)" }}
              >
                {p}
              </span>
            ))}
          </div>
        </div>
      ))}
    </div>
  );
};

export const AuditLogsPage: React.FC = () => {
  const [items, setItems] = useState<any[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    void (async () => {
      try {
        const res = await apiRequest("/admin/audit-logs?limit=50");
        setItems(res.data.items || []);
      } catch (err: any) {
        setError(err?.message || "Failed to load audit logs");
      } finally {
        setLoading(false);
      }
    })();
  }, []);

  if (loading) return <LoadingSkeleton rows={6} />;
  if (error) return <ErrorBanner message={error} />;
  if (items.length === 0) return <EmptyState title="No audit logs recorded" />;

  return (
    <div
      className="rounded-xl border overflow-x-auto"
      style={{ backgroundColor: "var(--bg-card)", borderColor: "var(--border-color)" }}
    >
      <table className="w-full text-sm text-left">
        <thead>
          <tr className="border-b text-xs uppercase" style={{ borderColor: "var(--border-color)", color: "var(--text-secondary)" }}>
            <th className="p-3">Actor</th>
            <th className="p-3">Role</th>
            <th className="p-3">Action</th>
            <th className="p-3">Result</th>
            <th className="p-3">Timestamp</th>
          </tr>
        </thead>
        <tbody>
          {items.map((l) => (
            <tr key={l.id} className="border-b" style={{ borderColor: "var(--border-color)" }}>
              <td className="p-3">{l.actorEmail}</td>
              <td className="p-3 font-mono text-xs">{l.actorRole}</td>
              <td className="p-3 font-mono text-xs">{l.action}</td>
              <td className="p-3"><StatusBadge status={l.result} /></td>
              <td className="p-3 text-xs" style={{ color: "var(--text-secondary)" }}>
                {new Date(l.createdAt).toLocaleString()}
              </td>
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
};

export const SettingsPage: React.FC = () => {
  const { user, refreshUser } = useAuth();
  const { theme, setTheme } = useTheme();
  const [newEmail, setNewEmail] = useState("");
  const [emailPassword, setEmailPassword] = useState("");
  const [currentPassword, setCurrentPassword] = useState("");
  const [newPassword, setNewPassword] = useState("");
  const [feedback, setFeedback] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);

  const handleEmailChange = async (e: React.FormEvent) => {
    e.preventDefault();
    setError(null);
    setFeedback(null);
    try {
      await apiRequest("/admin/settings/email", {
        method: "PATCH",
        body: JSON.stringify({ newEmail, currentPassword: emailPassword }),
      });
      setNewEmail("");
      setEmailPassword("");
      await refreshUser();
      setFeedback("Administrator login email updated.");
    } catch (err: any) {
      setError(err?.message || "Failed to update email");
    }
  };

  const handlePasswordChange = async (e: React.FormEvent) => {
    e.preventDefault();
    setError(null);
    setFeedback(null);
    try {
      await apiRequest("/admin/settings/password", {
        method: "PATCH",
        body: JSON.stringify({ currentPassword, newPassword }),
      });
      setCurrentPassword("");
      setNewPassword("");
      setFeedback("Password updated and old sessions revoked.");
    } catch (err: any) {
      setError(err?.message || "Failed to update password");
    }
  };

  return (
    <div className="space-y-6 max-w-2xl">
      {feedback && <SuccessBanner message={feedback} />}
      {error && <ErrorBanner message={error} />}

      <div
        className="rounded-xl border p-4 space-y-2"
        style={{ backgroundColor: "var(--bg-card)", borderColor: "var(--border-color)" }}
      >
        <h3 className="font-semibold text-sm">Administrator Profile & Theme</h3>
        <p className="text-xs" style={{ color: "var(--text-secondary)" }}>
          Email: {user?.email} • Role: {user?.role}
        </p>
        <div className="flex gap-2 pt-2">
          {(["dark", "light"] as const).map((t) => (
            <button
              key={t}
              onClick={() => setTheme(t)}
              className="px-4 py-1.5 rounded-lg text-xs font-semibold border capitalize"
              style={{
                backgroundColor: theme === t ? "var(--primary)" : "var(--bg-secondary)",
                borderColor: "var(--border-color)",
                color: theme === t ? "#00130E" : "var(--text-main)",
              }}
            >
              {t} Mode
            </button>
          ))}
        </div>
      </div>

      <form
        onSubmit={handleEmailChange}
        className="rounded-xl border p-4 space-y-3"
        style={{ backgroundColor: "var(--bg-card)", borderColor: "var(--border-color)" }}
      >
        <h3 className="font-semibold text-sm">Change Login Email</h3>
        <input
          type="email"
          required
          value={newEmail}
          onChange={(e) => setNewEmail(e.target.value)}
          placeholder="New email address"
          className="w-full px-3 py-2 rounded-xl border text-sm"
          style={{ backgroundColor: "var(--bg-secondary)", borderColor: "var(--border-color)", color: "var(--text-main)" }}
        />
        <input
          type="password"
          required
          value={emailPassword}
          onChange={(e) => setEmailPassword(e.target.value)}
          placeholder="Current password to confirm"
          className="w-full px-3 py-2 rounded-xl border text-sm"
          style={{ backgroundColor: "var(--bg-secondary)", borderColor: "var(--border-color)", color: "var(--text-main)" }}
        />
        <button
          type="submit"
          className="px-4 py-2 rounded-xl text-sm font-semibold"
          style={{ backgroundColor: "var(--primary)", color: "#00130E" }}
        >
          Update Email
        </button>
      </form>

      <form
        onSubmit={handlePasswordChange}
        className="rounded-xl border p-4 space-y-3"
        style={{ backgroundColor: "var(--bg-card)", borderColor: "var(--border-color)" }}
      >
        <h3 className="font-semibold text-sm">Change Password</h3>
        <input
          type="password"
          required
          value={currentPassword}
          onChange={(e) => setCurrentPassword(e.target.value)}
          placeholder="Current password"
          className="w-full px-3 py-2 rounded-xl border text-sm"
          style={{ backgroundColor: "var(--bg-secondary)", borderColor: "var(--border-color)", color: "var(--text-main)" }}
        />
        <input
          type="password"
          required
          minLength={8}
          value={newPassword}
          onChange={(e) => setNewPassword(e.target.value)}
          placeholder="New password (min 8 chars)"
          className="w-full px-3 py-2 rounded-xl border text-sm"
          style={{ backgroundColor: "var(--bg-secondary)", borderColor: "var(--border-color)", color: "var(--text-main)" }}
        />
        <button
          type="submit"
          className="px-4 py-2 rounded-xl text-sm font-semibold"
          style={{ backgroundColor: "var(--primary)", color: "#00130E" }}
        >
          Update Password
        </button>
      </form>
    </div>
  );
};
