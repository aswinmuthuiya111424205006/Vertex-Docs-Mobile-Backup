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
  const { user, hasPermission } = useAuth();
  const isSuperAdmin = ["SUPER_ADMIN", "MAIN_ADMIN"].includes(
    (user?.role || "").toUpperCase()
  );
  const canManageRoles = isSuperAdmin && hasPermission("ROLES_MANAGE");

  const [data, setData] = useState<any>(null);
  const [admins, setAdmins] = useState<any[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [feedback, setFeedback] = useState<string | null>(null);

  // Create Administrator modal state
  const [createOpen, setCreateOpen] = useState(false);
  const [fullName, setFullName] = useState("");
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [role, setRole] = useState<"OPERATIONS_ADMIN" | "FINANCE_ADMIN" | "SUPPORT_ADMIN">(
    "OPERATIONS_ADMIN"
  );
  const [createPerms, setCreatePerms] = useState<string[]>([]);
  const [createError, setCreateError] = useState<string | null>(null);
  const [submitting, setSubmitting] = useState(false);

  // Edit Permissions modal state
  const [editTarget, setEditTarget] = useState<any | null>(null);
  const [editPerms, setEditPerms] = useState<string[]>([]);
  const [editError, setEditError] = useState<string | null>(null);

  const baselineForRole = (rolesList: any[], targetRole: string): string[] => {
    const found = (rolesList || []).find(
      (r: any) => String(r.role || "").toUpperCase() === targetRole.toUpperCase()
    );
    return Array.isArray(found?.permissions) ? found.permissions : [];
  };

  const load = async () => {
    setLoading(true);
    setError(null);
    try {
      const rolesRes = await apiRequest("/admin/roles");
      const rolesData = rolesRes.data;
      setData(rolesData);

      if (hasPermission("USERS_VIEW") || canManageRoles) {
        const usersRes = await apiRequest("/admin/users?limit=50");
        const allUsers = usersRes.data?.items || [];
        setAdmins(allUsers.filter((u: any) => String(u.role || "").toUpperCase() !== "USER"));
      }
    } catch (err: any) {
      setError(err?.message || "Failed to load roles matrix");
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    void load();
  }, []);

  const openCreateModal = () => {
    const baseline = baselineForRole(data?.roles || [], "OPERATIONS_ADMIN");
    setFullName("");
    setEmail("");
    setPassword("");
    setRole("OPERATIONS_ADMIN");
    setCreatePerms(baseline);
    setCreateError(null);
    setCreateOpen(true);
  };

  const handleRoleChange = (
    nextRole: "OPERATIONS_ADMIN" | "FINANCE_ADMIN" | "SUPPORT_ADMIN"
  ) => {
    setRole(nextRole);
    setCreatePerms(baselineForRole(data?.roles || [], nextRole));
  };

  const handleCreateSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setCreateError(null);
    if (fullName.trim().length < 2 || !email.includes("@") || password.length < 8) {
      setCreateError("Provide valid full name, email, and password (minimum 8 characters).");
      return;
    }

    setSubmitting(true);
    try {
      await apiRequest("/admin/admins", {
        method: "POST",
        body: JSON.stringify({
          fullName: fullName.trim(),
          email: email.trim(),
          password,
          role,
          permissions: createPerms,
        }),
      });
      setPassword("");
      setCreateOpen(false);
      setFeedback(`Created ${role} administrator (${email.trim()}).`);
      await load();
    } catch (err: any) {
      setCreateError(err?.message || "Failed to create administrator");
    } finally {
      setSubmitting(false);
    }
  };

  const openEditPermissions = (admin: any) => {
    const baseline = baselineForRole(data?.roles || [], admin.role);
    const current = admin.useCustomPermissions && Array.isArray(admin.customPermissions)
      ? admin.customPermissions.filter((p: string) => baseline.includes(p))
      : baseline;
    setEditTarget(admin);
    setEditPerms(current);
    setEditError(null);
  };

  const handleEditSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!editTarget) return;
    setSubmitting(true);
    setEditError(null);
    try {
      await apiRequest(`/admin/admins/${editTarget.id}/permissions`, {
        method: "PATCH",
        body: JSON.stringify({
          permissions: editPerms,
          useCustomPermissions: true,
        }),
      });
      setFeedback(`Updated restricted permissions for ${editTarget.email}.`);
      setEditTarget(null);
      await load();
    } catch (err: any) {
      setEditError(err?.message || "Failed to update permissions");
    } finally {
      setSubmitting(false);
    }
  };

  if (loading) return <LoadingSkeleton rows={4} />;
  if (error) return <ErrorBanner message={error} onRetry={() => void load()} />;

  return (
    <div className="space-y-6">
      {feedback && <SuccessBanner message={feedback} />}

      <div className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h2 className="text-lg font-bold">Admin Management & Role Matrix</h2>
          <p className="text-xs" style={{ color: "var(--text-secondary)" }}>
            Manage restricted administrator accounts and review role permission baselines.
          </p>
        </div>
        {canManageRoles && (
          <button
            onClick={openCreateModal}
            className="px-4 py-2 rounded-xl text-sm font-semibold"
            style={{ backgroundColor: "var(--primary)", color: "#00130E" }}
          >
            Create Administrator
          </button>
        )}
      </div>

      {/* Active Administrators List */}
      <div
        className="rounded-xl border overflow-hidden"
        style={{ backgroundColor: "var(--bg-card)", borderColor: "var(--border-color)" }}
      >
        <div
          className="px-4 py-3 border-b font-semibold text-sm"
          style={{ borderColor: "var(--border-color)" }}
        >
          Administrators ({admins.length})
        </div>
        {admins.length === 0 ? (
          <div className="p-4">
            <EmptyState title="No administrators found" />
          </div>
        ) : (
          <div className="divide-y" style={{ borderColor: "var(--border-color)" }}>
            {admins.map((admin: any) => {
              const isTargetSuper = ["SUPER_ADMIN", "MAIN_ADMIN"].includes(
                String(admin.role || "").toUpperCase()
              );
              return (
                <div
                  key={admin.id}
                  className="p-4 flex flex-wrap items-center justify-between gap-3"
                >
                  <div>
                    <div className="font-semibold text-sm">
                      {admin.fullName || admin.email}
                    </div>
                    <div className="text-xs" style={{ color: "var(--text-secondary)" }}>
                      {admin.email} • <span className="font-mono">{admin.role}</span>
                      {admin.useCustomPermissions ? " • Restricted" : ""}
                    </div>
                  </div>
                  <div className="flex items-center gap-2">
                    <StatusBadge status={admin.isActive ? "ACTIVE" : "SUSPENDED"} />
                    {canManageRoles && !isTargetSuper && (
                      <button
                        onClick={() => openEditPermissions(admin)}
                        className="px-3 py-1.5 rounded-lg border text-xs font-medium"
                        style={{ borderColor: "var(--border-color)" }}
                      >
                        Edit Permissions
                      </button>
                    )}
                  </div>
                </div>
              );
            })}
          </div>
        )}
      </div>

      {/* Role Permission Matrix */}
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

      {/* Create Administrator Modal */}
      {createOpen && (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/60 p-4">
          <form
            onSubmit={handleCreateSubmit}
            className="w-full max-w-lg rounded-2xl border p-6 space-y-4 max-h-[90vh] overflow-y-auto"
            style={{ backgroundColor: "var(--bg-secondary)", borderColor: "var(--border-color)" }}
          >
            <h3 className="text-lg font-bold">Create Administrator</h3>
            {createError && <ErrorBanner message={createError} />}

            <div className="space-y-3">
              <div>
                <label className="block text-xs font-medium mb-1">Full Name</label>
                <input
                  type="text"
                  required
                  value={fullName}
                  onChange={(e) => setFullName(e.target.value)}
                  placeholder="Administrator Name"
                  className="w-full px-3 py-2 rounded-xl border text-sm bg-transparent"
                  style={{ borderColor: "var(--border-color)" }}
                />
              </div>
              <div>
                <label className="block text-xs font-medium mb-1">Email</label>
                <input
                  type="email"
                  required
                  value={email}
                  onChange={(e) => setEmail(e.target.value)}
                  placeholder="admin@example.com"
                  className="w-full px-3 py-2 rounded-xl border text-sm bg-transparent"
                  style={{ borderColor: "var(--border-color)" }}
                />
              </div>
              <div>
                <label className="block text-xs font-medium mb-1">Initial Password</label>
                <input
                  type="password"
                  required
                  minLength={8}
                  value={password}
                  onChange={(e) => setPassword(e.target.value)}
                  placeholder="Minimum 8 characters"
                  className="w-full px-3 py-2 rounded-xl border text-sm bg-transparent"
                  style={{ borderColor: "var(--border-color)" }}
                />
              </div>
              <div>
                <label className="block text-xs font-medium mb-1">Role</label>
                <select
                  aria-label="Admin Role"
                  value={role}
                  onChange={(e) =>
                    handleRoleChange(
                      e.target.value as "OPERATIONS_ADMIN" | "FINANCE_ADMIN" | "SUPPORT_ADMIN"
                    )
                  }
                  className="w-full px-3 py-2 rounded-xl border text-sm"
                  style={{ backgroundColor: "var(--bg-card)", borderColor: "var(--border-color)" }}
                >
                  <option value="OPERATIONS_ADMIN">OPERATIONS_ADMIN</option>
                  <option value="FINANCE_ADMIN">FINANCE_ADMIN</option>
                  <option value="SUPPORT_ADMIN">SUPPORT_ADMIN</option>
                </select>
              </div>
              <div>
                <div className="text-xs font-medium mb-1.5">
                  Restricted Permissions ({role} baseline)
                </div>
                <div className="grid grid-cols-1 sm:grid-cols-2 gap-1.5">
                  {baselineForRole(data?.roles || [], role).map((perm) => (
                    <label
                      key={perm}
                      className="flex items-center gap-2 text-xs font-mono cursor-pointer"
                    >
                      <input
                        type="checkbox"
                        checked={createPerms.includes(perm)}
                        onChange={(e) => {
                          if (e.target.checked) {
                            setCreatePerms((prev) => [...prev, perm]);
                          } else {
                            setCreatePerms((prev) => prev.filter((p) => p !== perm));
                          }
                        }}
                      />
                      <span>{perm}</span>
                    </label>
                  ))}
                </div>
              </div>
            </div>

            <div className="flex justify-end gap-2 pt-2">
              <button
                type="button"
                disabled={submitting}
                onClick={() => {
                  setPassword("");
                  setCreateOpen(false);
                }}
                className="px-4 py-2 rounded-xl border text-sm"
                style={{ borderColor: "var(--border-color)" }}
              >
                Cancel
              </button>
              <button
                type="submit"
                disabled={submitting}
                className="px-4 py-2 rounded-xl text-sm font-semibold"
                style={{ backgroundColor: "var(--primary)", color: "#00130E" }}
              >
                {submitting ? "Creating..." : "Create Admin"}
              </button>
            </div>
          </form>
        </div>
      )}

      {/* Edit Permissions Modal */}
      {editTarget && (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/60 p-4">
          <form
            onSubmit={handleEditSubmit}
            className="w-full max-w-lg rounded-2xl border p-6 space-y-4 max-h-[90vh] overflow-y-auto"
            style={{ backgroundColor: "var(--bg-secondary)", borderColor: "var(--border-color)" }}
          >
            <h3 className="text-lg font-bold">Edit Permissions: {editTarget.email}</h3>
            <p className="text-xs font-mono" style={{ color: "var(--text-secondary)" }}>
              Role: {editTarget.role}
            </p>
            {editError && <ErrorBanner message={editError} />}

            <div className="grid grid-cols-1 sm:grid-cols-2 gap-1.5">
              {baselineForRole(data?.roles || [], editTarget.role).map((perm) => (
                <label
                  key={perm}
                  className="flex items-center gap-2 text-xs font-mono cursor-pointer"
                >
                  <input
                    type="checkbox"
                    checked={editPerms.includes(perm)}
                    onChange={(e) => {
                      if (e.target.checked) {
                        setEditPerms((prev) => [...prev, perm]);
                      } else {
                        setEditPerms((prev) => prev.filter((p) => p !== perm));
                      }
                    }}
                  />
                  <span>{perm}</span>
                </label>
              ))}
            </div>

            <div className="flex justify-end gap-2 pt-2">
              <button
                type="button"
                disabled={submitting}
                onClick={() => setEditTarget(null)}
                className="px-4 py-2 rounded-xl border text-sm"
                style={{ borderColor: "var(--border-color)" }}
              >
                Cancel
              </button>
              <button
                type="submit"
                disabled={submitting}
                className="px-4 py-2 rounded-xl text-sm font-semibold"
                style={{ backgroundColor: "var(--primary)", color: "#00130E" }}
              >
                {submitting ? "Saving..." : "Save Permissions"}
              </button>
            </div>
          </form>
        </div>
      )}
    </div>
  );
};

export const AuditLogsPage: React.FC = () => {
  const [view, setView] = useState<"audit" | "login">("audit");
  const [items, setItems] = useState<any[]>([]);
  const [loginItems, setLoginItems] = useState<any[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  const load = async (activeView = view) => {
    setLoading(true);
    setError(null);
    try {
      if (activeView === "audit") {
        const res = await apiRequest("/admin/audit-logs?limit=50");
        setItems(res.data?.items || []);
      } else {
        const res = await apiRequest("/admin/login-history?limit=50");
        setLoginItems(res.data?.items || []);
      }
    } catch (err: any) {
      setError(
        err?.message ||
          (activeView === "audit" ? "Failed to load audit logs" : "Failed to load login history")
      );
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    void load(view);
  }, [view]);

  const formatLoginEvent = (row: any) => {
    if (row.failureReason === "LOGOUT") return "LOGOUT";
    return row.success ? "LOGIN" : "LOGIN_FAILED";
  };

  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <div className="flex gap-2">
          <button
            type="button"
            onClick={() => setView("audit")}
            className="px-3 py-1.5 rounded-lg text-xs font-semibold border"
            style={{
              backgroundColor: view === "audit" ? "var(--primary)" : "var(--bg-card)",
              borderColor: "var(--border-color)",
              color: view === "audit" ? "#00130E" : "var(--text-main)",
            }}
          >
            All Audit Logs
          </button>
          <button
            type="button"
            onClick={() => setView("login")}
            className="px-3 py-1.5 rounded-lg text-xs font-semibold border"
            style={{
              backgroundColor: view === "login" ? "var(--primary)" : "var(--bg-card)",
              borderColor: "var(--border-color)",
              color: view === "login" ? "#00130E" : "var(--text-main)",
            }}
          >
            Login History
          </button>
        </div>

        <button
          type="button"
          onClick={() => void load(view)}
          className="px-3 py-1.5 rounded-lg text-xs font-semibold border"
          style={{
            backgroundColor: "var(--bg-card)",
            borderColor: "var(--border-color)",
            color: "var(--text-main)",
          }}
        >
          Refresh
        </button>
      </div>

      {loading ? (
        <LoadingSkeleton rows={6} />
      ) : error ? (
        <ErrorBanner message={error} onRetry={() => void load(view)} />
      ) : view === "audit" ? (
        items.length === 0 ? (
          <EmptyState title="No audit logs recorded" />
        ) : (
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
        )
      ) : loginItems.length === 0 ? (
        <EmptyState title="No login history recorded" />
      ) : (
        <div
          className="rounded-xl border overflow-x-auto"
          style={{ backgroundColor: "var(--bg-card)", borderColor: "var(--border-color)" }}
        >
          <table className="w-full text-sm text-left">
            <thead>
              <tr className="border-b text-xs uppercase" style={{ borderColor: "var(--border-color)", color: "var(--text-secondary)" }}>
                <th className="p-3">Event</th>
                <th className="p-3">Email</th>
                <th className="p-3">Role</th>
                <th className="p-3">Details</th>
                <th className="p-3">IP</th>
                <th className="p-3">Timestamp</th>
              </tr>
            </thead>
            <tbody>
              {loginItems.map((h) => (
                <tr key={h.id} className="border-b" style={{ borderColor: "var(--border-color)" }}>
                  <td className="p-3"><StatusBadge status={formatLoginEvent(h)} /></td>
                  <td className="p-3">{h.email}</td>
                  <td className="p-3 font-mono text-xs">{h.role || "-"}</td>
                  <td className="p-3 text-xs" style={{ color: "var(--text-secondary)" }}>
                    {h.failureReason === "LOGOUT"
                      ? "Signed out"
                      : h.success
                      ? "Authenticated"
                      : h.failureReason || "Failed"}
                  </td>
                  <td className="p-3 font-mono text-xs" style={{ color: "var(--text-secondary)" }}>
                    {h.ipAddress || "-"}
                  </td>
                  <td className="p-3 text-xs" style={{ color: "var(--text-secondary)" }}>
                    {new Date(h.createdAt).toLocaleString()}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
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
