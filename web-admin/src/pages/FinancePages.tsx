import React, { useEffect, useState } from "react";
import { apiRequest } from "../api/client";
import { useAuth } from "../context/AuthContext";
import {
  ConfirmModal,
  EmptyState,
  ErrorBanner,
  KpiCard,
  LoadingSkeleton,
  StatusBadge,
  SuccessBanner,
  formatInrFromPaise,
} from "../components/UiPrimitives";

export const SubscriptionsPage: React.FC = () => {
  const [data, setData] = useState<any>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  const load = async () => {
    setLoading(true);
    setError(null);
    try {
      const res = await apiRequest("/admin/subscriptions");
      setData(res.data);
    } catch (err: any) {
      setError(err?.message || "Failed to load subscriptions");
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    void load();
  }, []);

  if (loading) return <LoadingSkeleton rows={5} />;
  if (error) return <ErrorBanner message={error} onRetry={() => void load()} />;
  if (!data) return <EmptyState title="Data unavailable" />;

  const s = data.summary || {};
  return (
    <div className="space-y-6">
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-4">
        <KpiCard label="Active Pro" value={s.activeCount ?? 0} />
        <KpiCard label="Free Users" value={s.freeCount ?? 0} />
        <KpiCard label="Expired" value={s.expiredCount ?? 0} />
        <KpiCard label="Cancelled" value={s.cancelledCount ?? 0} />
      </div>

      <div
        className="rounded-xl border p-4"
        style={{ backgroundColor: "var(--bg-card)", borderColor: "var(--border-color)" }}
      >
        <h3 className="text-sm font-semibold mb-3">Configured Plans</h3>
        {(!data.plans || data.plans.length === 0) ? (
          <EmptyState title="No subscription plans in database" />
        ) : (
          <div className="grid grid-cols-1 md:grid-cols-3 gap-4">
            {data.plans.map((p: any) => (
              <div
                key={p.id}
                className="rounded-xl border p-4"
                style={{ backgroundColor: "var(--bg-secondary)", borderColor: "var(--border-color)" }}
              >
                <div className="flex justify-between items-center">
                  <span className="font-bold">{p.name}</span>
                  <StatusBadge status={p.isActive ? "ACTIVE" : "INACTIVE"} />
                </div>
                <div className="text-xl font-bold mt-2">{formatInrFromPaise(p.pricePaise)}</div>
                <div className="text-xs mt-1" style={{ color: "var(--text-secondary)" }}>
                  Cycle: {p.billingCycle} • {p.durationDays} days
                </div>
              </div>
            ))}
          </div>
        )}
      </div>

      <div
        className="rounded-xl border p-4 overflow-x-auto"
        style={{ backgroundColor: "var(--bg-card)", borderColor: "var(--border-color)" }}
      >
        <h3 className="text-sm font-semibold mb-3">Subscription Transactions</h3>
        {(!data.transactions || data.transactions.length === 0) ? (
          <EmptyState title="No subscription transactions recorded" />
        ) : (
          <table className="w-full text-sm text-left">
            <thead>
              <tr className="border-b text-xs uppercase" style={{ borderColor: "var(--border-color)", color: "var(--text-secondary)" }}>
                <th className="p-2">User</th>
                <th className="p-2">Plan</th>
                <th className="p-2">Amount</th>
                <th className="p-2">Status</th>
                <th className="p-2">Date</th>
              </tr>
            </thead>
            <tbody>
              {data.transactions.map((t: any) => (
                <tr key={t.id} className="border-b" style={{ borderColor: "var(--border-color)" }}>
                  <td className="p-2">{t.user?.email || "Anonymized"}</td>
                  <td className="p-2">{t.planName} ({t.billingCycle})</td>
                  <td className="p-2">{formatInrFromPaise(t.amount)}</td>
                  <td className="p-2"><StatusBadge status={t.status} /></td>
                  <td className="p-2 text-xs" style={{ color: "var(--text-secondary)" }}>
                    {new Date(t.createdAt).toLocaleString()}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        )}
      </div>
    </div>
  );
};

export const PaymentsPage: React.FC = () => {
  const { hasPermission } = useAuth();
  const canRefund = hasPermission("PAYMENTS_REFUND");

  const [data, setData] = useState<any>(null);
  const [statusFilter, setStatusFilter] = useState("ALL");
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [feedback, setFeedback] = useState<string | null>(null);
  const [refundTarget, setRefundTarget] = useState<any>(null);
  const [refundReason, setRefundReason] = useState("");
  const [refunding, setRefunding] = useState(false);

  const load = async () => {
    setLoading(true);
    setError(null);
    try {
      const res = await apiRequest(`/admin/payments?status=${statusFilter}`);
      setData(res.data);
    } catch (err: any) {
      setError(err?.message || "Failed to load payments");
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    void load();
  }, [statusFilter]);

  const handleRefund = async () => {
    if (!refundTarget || refundReason.trim().length < 3) return;
    setRefunding(true);
    setError(null);
    try {
      await apiRequest(`/admin/payments/${refundTarget.id}/refund`, {
        method: "POST",
        body: JSON.stringify({ reason: refundReason.trim() }),
      });
      setFeedback(`Refund processed for order ${refundTarget.orderId}`);
      setRefundTarget(null);
      setRefundReason("");
      await load();
    } catch (err: any) {
      setError(err?.message || "Refund failed");
      setRefundTarget(null);
    } finally {
      setRefunding(false);
    }
  };

  if (loading) return <LoadingSkeleton rows={5} />;
  if (error && !data) return <ErrorBanner message={error} onRetry={() => void load()} />;
  const s = data?.summary || {};

  return (
    <div className="space-y-6">
      {feedback && <SuccessBanner message={feedback} />}
      {error && <ErrorBanner message={error} />}

      <div className="grid grid-cols-2 lg:grid-cols-4 gap-4">
        <KpiCard label="Verified Revenue" value={formatInrFromPaise(s.totalCapturedPaise)} />
        <KpiCard label="Captured Payments" value={s.capturedCount ?? 0} />
        <KpiCard label="Failed Payments" value={s.failedCount ?? 0} />
        <KpiCard label="Refunded / Disputes" value={`${s.refundedCount ?? 0} / ${s.disputeCount ?? 0}`} />
      </div>

      <div className="flex justify-between items-center">
        <span className="text-xs" style={{ color: "var(--text-secondary)" }}>
          Razorpay Gateway: {data?.razorpayConfigured ? "Configured" : "Not configured"}
        </span>
        <select
          value={statusFilter}
          onChange={(e) => setStatusFilter(e.target.value)}
          className="px-3 py-1.5 rounded-xl border text-sm"
          style={{
            backgroundColor: "var(--bg-card)",
            borderColor: "var(--border-color)",
            color: "var(--text-main)",
          }}
        >
          <option value="ALL">All Status</option>
          <option value="CAPTURED">CAPTURED</option>
          <option value="PENDING">PENDING</option>
          <option value="FAILED">FAILED</option>
          <option value="REFUNDED">REFUNDED</option>
        </select>
      </div>

      {(!data?.items || data.items.length === 0) ? (
        <EmptyState title="No Razorpay transactions found" />
      ) : (
        <div
          className="rounded-xl border overflow-x-auto"
          style={{ backgroundColor: "var(--bg-card)", borderColor: "var(--border-color)" }}
        >
          <table className="w-full text-sm text-left">
            <thead>
              <tr className="border-b text-xs uppercase" style={{ borderColor: "var(--border-color)", color: "var(--text-secondary)" }}>
                <th className="p-3">Order / Payment ID</th>
                <th className="p-3">User</th>
                <th className="p-3">Amount</th>
                <th className="p-3">Status</th>
                <th className="p-3">Date</th>
                {canRefund && <th className="p-3">Action</th>}
              </tr>
            </thead>
            <tbody>
              {data.items.map((p: any) => (
                <tr key={p.id} className="border-b" style={{ borderColor: "var(--border-color)" }}>
                  <td className="p-3 font-mono text-xs">
                    <div>{p.orderId}</div>
                    <div style={{ color: "var(--text-secondary)" }}>{p.paymentId || "-"}</div>
                  </td>
                  <td className="p-3">{p.user?.email || "Anonymized"}</td>
                  <td className="p-3 font-semibold">{formatInrFromPaise(p.amount)}</td>
                  <td className="p-3"><StatusBadge status={p.status} /></td>
                  <td className="p-3 text-xs" style={{ color: "var(--text-secondary)" }}>
                    {new Date(p.createdAt).toLocaleString()}
                  </td>
                  {canRefund && (
                    <td className="p-3">
                      {p.status === "CAPTURED" && p.paymentId ? (
                        <button
                          onClick={() => setRefundTarget(p)}
                          className="px-2.5 py-1 rounded-lg text-xs font-semibold border border-red-500/40 text-red-400 hover:bg-red-500/10"
                        >
                          Refund
                        </button>
                      ) : (
                        <span className="text-xs" style={{ color: "var(--text-secondary)" }}>-</span>
                      )}
                    </td>
                  )}
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}

      <ConfirmModal
        open={Boolean(refundTarget)}
        title="Confirm Razorpay Refund"
        description={`Issue full refund of ${formatInrFromPaise(refundTarget?.amount)} for order ${refundTarget?.orderId}?`}
        confirmLabel="Issue Refund"
        danger
        loading={refunding}
        onConfirm={() => void handleRefund()}
        onCancel={() => setRefundTarget(null)}
      >
        <input
          value={refundReason}
          onChange={(e) => setRefundReason(e.target.value)}
          placeholder="Enter refund reason (required, min 3 chars)"
          className="w-full px-3 py-2 rounded-xl border text-sm"
          style={{
            backgroundColor: "var(--bg-card)",
            borderColor: "var(--border-color)",
            color: "var(--text-main)",
          }}
        />
      </ConfirmModal>
    </div>
  );
};
