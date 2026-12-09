import React, { useEffect, useState } from "react";
import { Search, Shield, UserCheck, UserX } from "lucide-react";
import { apiRequest } from "../api/client";
import { useAuth } from "../context/AuthContext";
import {
  ConfirmModal,
  EmptyState,
  ErrorBanner,
  LoadingSkeleton,
  StatusBadge,
  SuccessBanner,
  formatBytes,
} from "../components/UiPrimitives";

export const UsersPage: React.FC = () => {
  const { hasPermission } = useAuth();
  const canManageUsers = hasPermission("USERS_MANAGE");
  const canManageRoles = hasPermission("ROLES_MANAGE");

  const [items, setItems] = useState<any[]>([]);
  const [presence, setPresence] = useState<any>(null);
  const [pagination, setPagination] = useState({ page: 1, totalPages: 1, total: 0 });
  const [search, setSearch] = useState("");
  const [roleFilter, setRoleFilter] = useState("ALL");
  const [statusFilter, setStatusFilter] = useState("ALL");
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [feedback, setFeedback] = useState<string | null>(null);
  const [selectedUser, setSelectedUser] = useState<any>(null);

  const [confirmState, setConfirmState] = useState<{
    open: boolean;
    type: "STATUS" | "ROLE";
    user: any;
    nextActive?: boolean;
    nextRole?: string;
  }>({ open: false, type: "STATUS", user: null });
  const [actionLoading, setActionLoading] = useState(false);

  const load = async (page = 1) => {
    setLoading(true);
    setError(null);
    try {
      const q = new URLSearchParams({
        page: String(page),
        limit: "15",
        role: roleFilter,
        status: statusFilter,
      });
      if (search.trim()) q.set("search", search.trim());
      const res = await apiRequest(`/admin/users?${q.toString()}`);
      const loadedItems = res.data.items || [];
      setItems(loadedItems);
      setPagination(res.data.pagination || { page: 1, totalPages: 1, total: 0 });
      try {
        const ids = loadedItems
          .map((u: any) => u?.id)
          .filter((id: unknown): id is string => typeof id === "string" && id.length > 0);
        const presenceUrl =
          ids.length > 0
            ? `/admin/presence?userIds=${encodeURIComponent(ids.join(","))}`
            : "/admin/presence";
        const presenceRes = await apiRequest(presenceUrl);
        setPresence(presenceRes.data);
      } catch {
        // Presence fetch is best-effort
      }
    } catch (err: any) {
      setError(err?.message || "Failed to load users");
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    void load(1);
  }, [roleFilter, statusFilter]);

  const openUserDetail = async (id: string) => {
    try {
      const res = await apiRequest(`/admin/users/${id}`);
      setSelectedUser(res.data);
    } catch (err: any) {
      setError(err?.message || "Failed to load user details");
    }
  };

  const executeConfirmedAction = async () => {
    if (!confirmState.user) return;
    setActionLoading(true);
    setFeedback(null);
    try {
      if (confirmState.type === "STATUS") {
        await apiRequest(`/admin/users/${confirmState.user.id}/status`, {
          method: "PATCH",
          body: JSON.stringify({
            isActive: confirmState.nextActive,
            reason: confirmState.nextActive ? undefined : "Suspended via Web Admin Control Center",
          }),
        });
        setFeedback(
          `${confirmState.user.email} ${confirmState.nextActive ? "reactivated" : "suspended"}.`
        );
      } else if (confirmState.type === "ROLE" && confirmState.nextRole) {
        await apiRequest(`/admin/users/${confirmState.user.id}/role`, {
          method: "PATCH",
          body: JSON.stringify({ role: confirmState.nextRole }),
        });
        setFeedback(`Updated role for ${confirmState.user.email} to ${confirmState.nextRole}.`);
      }
      setConfirmState({ open: false, type: "STATUS", user: null });
      await load(pagination.page);
    } catch (err: any) {
      setError(err?.message || "Action failed");
      setConfirmState({ open: false, type: "STATUS", user: null });
    } finally {
      setActionLoading(false);
    }
  };

  return (
    <div className="space-y-4">
      {feedback && <SuccessBanner message={feedback} />}
      {error && <ErrorBanner message={error} onRetry={() => void load(pagination.page)} />}

      <div className="flex flex-wrap gap-3 items-center justify-between">
        <form
          onSubmit={(e) => {
            e.preventDefault();
            void load(1);
          }}
          className="flex items-center gap-2 flex-1 min-w-[240px]"
        >
          <div className="relative flex-1 max-w-md">
            <Search className="w-4 h-4 absolute left-3 top-2.5" style={{ color: "var(--text-secondary)" }} />
            <input
              value={search}
              onChange={(e) => setSearch(e.target.value)}
              placeholder="Search by name, email, or user ID..."
              className="w-full pl-9 pr-3 py-2 rounded-xl border text-sm"
              style={{
                backgroundColor: "var(--bg-card)",
                borderColor: "var(--border-color)",
                color: "var(--text-main)",
              }}
            />
          </div>
          <button
            type="submit"
            className="px-4 py-2 rounded-xl text-sm font-semibold"
            style={{ backgroundColor: "var(--primary)", color: "#00130E" }}
          >
            Search
          </button>
        </form>

        <div className="flex gap-2">
          <select
            value={roleFilter}
            onChange={(e) => setRoleFilter(e.target.value)}
            className="px-3 py-2 rounded-xl border text-sm"
            style={{
              backgroundColor: "var(--bg-card)",
              borderColor: "var(--border-color)",
              color: "var(--text-main)",
            }}
          >
            <option value="ALL">All Roles</option>
            <option value="USER">USER</option>
            <option value="SUPER_ADMIN">SUPER_ADMIN</option>
            <option value="OPERATIONS_ADMIN">OPERATIONS_ADMIN</option>
            <option value="FINANCE_ADMIN">FINANCE_ADMIN</option>
            <option value="SUPPORT_ADMIN">SUPPORT_ADMIN</option>
          </select>

          <select
            value={statusFilter}
            onChange={(e) => setStatusFilter(e.target.value)}
            className="px-3 py-2 rounded-xl border text-sm"
            style={{
              backgroundColor: "var(--bg-card)",
              borderColor: "var(--border-color)",
              color: "var(--text-main)",
            }}
          >
            <option value="ALL">All Status</option>
            <option value="ACTIVE">Active</option>
            <option value="SUSPENDED">Suspended</option>
            <option value="DELETION_REQUESTED">Deletion Requested</option>
          </select>
        </div>
      </div>

      {loading ? (
        <LoadingSkeleton rows={6} />
      ) : items.length === 0 ? (
        <EmptyState title="No users match your filters" />
      ) : (
        <div className="space-y-3">
          {presence && (
            <div
              className="rounded-xl p-3 border flex flex-wrap items-center gap-3 text-xs"
              style={{ backgroundColor: "var(--bg-card)", borderColor: "var(--border-color)" }}
            >
              <StatusBadge status={`ONLINE: ${presence.onlineCount ?? 0}`} />
              <StatusBadge status={`OFFLINE: ${presence.offlineCount ?? 0}`} />
              <StatusBadge status={`ACTIVE SESSIONS: ${presence.activeSessionsCount ?? 0}`} />
            </div>
          )}
          <div
            className="rounded-xl border overflow-x-auto"
            style={{ backgroundColor: "var(--bg-card)", borderColor: "var(--border-color)" }}
          >
          <table className="w-full text-sm text-left">
            <thead>
              <tr className="border-b text-xs uppercase" style={{ borderColor: "var(--border-color)", color: "var(--text-secondary)" }}>
                <th className="p-3">User</th>
                <th className="p-3">Role</th>
                <th className="p-3">Plan</th>
                <th className="p-3">Storage</th>
                <th className="p-3">Status</th>
                <th className="p-3">Actions</th>
              </tr>
            </thead>
            <tbody>
              {items.map((u) => (
                <tr key={u.id} className="border-b" style={{ borderColor: "var(--border-color)" }}>
                  <td className="p-3">
                    <button
                      onClick={() => void openUserDetail(u.id)}
                      className="text-left hover:underline"
                    >
                      <div className="font-semibold">{u.fullName || "Unnamed User"}</div>
                      <div className="text-xs" style={{ color: "var(--text-secondary)" }}>
                        {u.email}
                      </div>
                    </button>
                  </td>
                  <td className="p-3 font-mono text-xs">{u.role}</td>
                  <td className="p-3 text-xs">{u.subscriptionStatus} ({u.storagePlan})</td>
                  <td className="p-3 text-xs">{formatBytes(u.storageUsedBytes)}</td>
                  <td className="p-3">
                    <div className="flex flex-wrap gap-1.5">
                      <StatusBadge status={u.isActive ? "ACTIVE" : "SUSPENDED"} />
                      {(() => {
                        if (!presence) return null;
                        const mappedStatus = presence.statusesByUserId?.[u.id];
                        if (mappedStatus === "ONLINE" || mappedStatus === "OFFLINE") {
                          return <StatusBadge status={mappedStatus} />;
                        }
                        if ((presence.onlineUsers || []).some((ou: any) => ou.id === u.id)) {
                          return <StatusBadge status="ONLINE" />;
                        }
                        if ((presence.offlineUsers || []).some((ou: any) => ou.id === u.id)) {
                          return <StatusBadge status="OFFLINE" />;
                        }
                        return null;
                      })()}
                    </div>
                  </td>
                  <td className="p-3">
                    <div className="flex items-center gap-2">
                      {canManageUsers && (
                        <button
                          onClick={() =>
                            setConfirmState({
                              open: true,
                              type: "STATUS",
                              user: u,
                              nextActive: !u.isActive,
                            })
                          }
                          className="p-1.5 rounded-lg border text-xs"
                          style={{ borderColor: "var(--border-color)" }}
                          title={u.isActive ? "Suspend user" : "Reactivate user"}
                        >
                          {u.isActive ? <UserX className="w-4 h-4 text-red-400" /> : <UserCheck className="w-4 h-4 text-emerald-400" />}
                        </button>
                      )}
                      {canManageRoles && (
                        <select
                          aria-label={`Change role for ${u.email}`}
                          value={u.role}
                          onChange={(e) =>
                            setConfirmState({
                              open: true,
                              type: "ROLE",
                              user: u,
                              nextRole: e.target.value,
                            })
                          }
                          className="px-2 py-1 rounded-lg border text-xs"
                          style={{
                            backgroundColor: "var(--bg-secondary)",
                            borderColor: "var(--border-color)",
                            color: "var(--text-main)",
                          }}
                        >
                          <option value="USER">USER</option>
                          <option value="SUPPORT_ADMIN">SUPPORT_ADMIN</option>
                          <option value="FINANCE_ADMIN">FINANCE_ADMIN</option>
                          <option value="OPERATIONS_ADMIN">OPERATIONS_ADMIN</option>
                          <option value="SUPER_ADMIN">SUPER_ADMIN</option>
                        </select>
                      )}
                    </div>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
          </div>
        </div>
      )}

      <div className="flex items-center justify-between text-xs" style={{ color: "var(--text-secondary)" }}>
        <span>Total: {pagination.total} users</span>
        <div className="flex gap-2">
          <button
            disabled={pagination.page <= 1}
            onClick={() => void load(pagination.page - 1)}
            className="px-3 py-1.5 rounded-lg border disabled:opacity-40"
            style={{ borderColor: "var(--border-color)" }}
          >
            Previous
          </button>
          <span className="px-2 py-1.5">
            Page {pagination.page} / {pagination.totalPages}
          </span>
          <button
            disabled={pagination.page >= pagination.totalPages}
            onClick={() => void load(pagination.page + 1)}
            className="px-3 py-1.5 rounded-lg border disabled:opacity-40"
            style={{ borderColor: "var(--border-color)" }}
          >
            Next
          </button>
        </div>
      </div>

      {selectedUser && (
        <div
          className="rounded-xl border p-4 space-y-2"
          style={{ backgroundColor: "var(--bg-secondary)", borderColor: "var(--border-color)" }}
        >
          <div className="flex justify-between items-center">
            <h4 className="font-bold flex items-center gap-2">
              <Shield className="w-4 h-4" style={{ color: "var(--primary)" }} />
              {selectedUser.user.email}
            </h4>
            <button onClick={() => setSelectedUser(null)} className="text-xs underline">
              Close
            </button>
          </div>
          <p className="text-xs" style={{ color: "var(--text-secondary)" }}>
            ID: {selectedUser.user.id} • Role: {selectedUser.user.role} • Cloud AI Consent:{" "}
            {selectedUser.user.cloudAiConsent ? "Granted" : "Not granted"} • Registered:{" "}
            {new Date(selectedUser.user.createdAt).toLocaleString()}
          </p>
        </div>
      )}

      <ConfirmModal
        open={confirmState.open}
        title={confirmState.type === "ROLE" ? "Confirm Role Change" : "Confirm Account Status Change"}
        description={
          confirmState.type === "ROLE"
            ? `Change role for ${confirmState.user?.email} to ${confirmState.nextRole}? This action is audited.`
            : `${confirmState.nextActive ? "Reactivate" : "Suspend"} ${confirmState.user?.email}?`
        }
        danger={confirmState.type === "STATUS" && !confirmState.nextActive}
        loading={actionLoading}
        onConfirm={() => void executeConfirmedAction()}
        onCancel={() => setConfirmState({ open: false, type: "STATUS", user: null })}
      />
    </div>
  );
};
