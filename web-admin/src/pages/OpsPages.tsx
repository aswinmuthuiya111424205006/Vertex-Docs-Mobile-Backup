import React, { useEffect, useState } from "react";
import { Bar, BarChart, CartesianGrid, ResponsiveContainer, Tooltip, XAxis, YAxis } from "recharts";
import { apiRequest } from "../api/client";
import {
  EmptyState,
  ErrorBanner,
  KpiCard,
  LoadingSkeleton,
  StatusBadge,
  formatBytes,
} from "../components/UiPrimitives";

export const AiManagementPage: React.FC = () => {
  const [data, setData] = useState<any>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  const load = async () => {
    setLoading(true);
    setError(null);
    try {
      const res = await apiRequest("/admin/ai");
      setData(res.data);
    } catch (err: any) {
      setError(err?.message || "Failed to load AI telemetry");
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

  const m = data.metrics || {};
  const ol = data.ollama || {};

  return (
    <div className="space-y-6">
      <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-4">
        <KpiCard
          label="Ollama / Qwen"
          value={ol.isOnline ? "ONLINE" : "OFFLINE"}
          sublabel={`Model: ${data.configuredModel} • ${ol.latencyMs != null ? `${ol.latencyMs}ms` : "No response"}`}
        />
        <KpiCard
          label="Total AI Requests"
          value={m.totalRequests ?? 0}
          sublabel={`${m.successfulRequests ?? 0} ok • ${m.failedRequests ?? 0} failed`}
        />
        <KpiCard
          label="Daily / Monthly"
          value={`${m.dailyRequests ?? 0} / ${m.monthlyRequests ?? 0}`}
          sublabel={`Tunnel: ${data.tunnelEnabled ? data.tunnelAccessMode : "Disabled"}`}
        />
        <KpiCard
          label="Cloud AI Consent"
          value={`${m.consentedUsers ?? 0} granted`}
          sublabel={`${m.nonConsentedUsers ?? 0} not consented`}
        />
      </div>

      <div
        className="rounded-xl border p-4"
        style={{ backgroundColor: "var(--bg-card)", borderColor: "var(--border-color)" }}
      >
        <div className="flex items-center justify-between mb-3">
          <h3 className="text-sm font-semibold">Live Model & Tunnel Status</h3>
          <StatusBadge status={ol.isOnline ? "ONLINE" : "OFFLINE"} />
        </div>
        <p className="text-xs" style={{ color: "var(--text-secondary)" }}>
          Provider: {data.provider} • Location: {ol.processingLocation} • Available models:{" "}
          {(ol.availableModels || []).join(", ") || "None detected"}
          {ol.error ? ` • Error: ${ol.error}` : ""}
        </p>
      </div>

      <div
        className="rounded-xl border p-4 overflow-x-auto"
        style={{ backgroundColor: "var(--bg-card)", borderColor: "var(--border-color)" }}
      >
        <h3 className="text-sm font-semibold mb-3">Today's AI Quota Usage by User</h3>
        {(!data.topDailyUsers || data.topDailyUsers.length === 0) ? (
          <EmptyState title="No AI usage recorded today" />
        ) : (
          <table className="w-full text-sm text-left">
            <thead>
              <tr className="border-b text-xs uppercase" style={{ borderColor: "var(--border-color)", color: "var(--text-secondary)" }}>
                <th className="p-2">User</th>
                <th className="p-2">Plan</th>
                <th className="p-2">Messages</th>
                <th className="p-2">Summaries</th>
                <th className="p-2">Workflows</th>
              </tr>
            </thead>
            <tbody>
              {data.topDailyUsers.map((u: any) => (
                <tr key={u.userId} className="border-b" style={{ borderColor: "var(--border-color)" }}>
                  <td className="p-2">{u.email}</td>
                  <td className="p-2">{u.subscriptionStatus}</td>
                  <td className="p-2">{u.messagesCount}</td>
                  <td className="p-2">{u.summariesCount}</td>
                  <td className="p-2">{u.workflowsCount}</td>
                </tr>
              ))}
            </tbody>
          </table>
        )}
      </div>
    </div>
  );
};

export const DocumentsAnalyticsPage: React.FC = () => {
  const [data, setData] = useState<any>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    void (async () => {
      try {
        const res = await apiRequest("/admin/documents/analytics?days=30");
        setData(res.data);
      } catch (err: any) {
        setError(err?.message || "Failed to load document analytics");
      } finally {
        setLoading(false);
      }
    })();
  }, []);

  if (loading) return <LoadingSkeleton rows={5} />;
  if (error) return <ErrorBanner message={error} />;
  if (!data) return <EmptyState title="Data unavailable" />;

  const ops = data.operationsByTool || [];
  return (
    <div className="space-y-6">
      <div
        className="rounded-xl border p-4"
        style={{ backgroundColor: "var(--bg-card)", borderColor: "var(--border-color)" }}
      >
        <h3 className="text-sm font-semibold mb-4">Operations by Document Tool (Last 30 Days)</h3>
        {ops.length === 0 ? (
          <EmptyState title="No document operations logged yet" subtitle="Operations are recorded automatically without storing document content." />
        ) : (
          <div className="h-64">
            <ResponsiveContainer width="100%" height="100%">
              <BarChart data={ops}>
                <CartesianGrid strokeDasharray="3 3" stroke="var(--border-color)" opacity={0.4} />
                <XAxis dataKey="tool" stroke="var(--text-secondary)" fontSize={11} />
                <YAxis stroke="var(--text-secondary)" fontSize={11} />
                <Tooltip />
                <Bar dataKey="success" fill="#00C96B" radius={[4, 4, 0, 0]} />
                <Bar dataKey="failed" fill="#ef4444" radius={[4, 4, 0, 0]} />
              </BarChart>
            </ResponsiveContainer>
          </div>
        )}
      </div>

      <div
        className="rounded-xl border p-4 overflow-x-auto"
        style={{ backgroundColor: "var(--bg-card)", borderColor: "var(--border-color)" }}
      >
        <h3 className="text-sm font-semibold mb-3">Tool Breakdown</h3>
        {ops.length === 0 ? (
          <EmptyState title="No operations recorded" />
        ) : (
          <table className="w-full text-sm text-left">
            <thead>
              <tr className="border-b text-xs uppercase" style={{ borderColor: "var(--border-color)", color: "var(--text-secondary)" }}>
                <th className="p-2">Tool</th>
                <th className="p-2">Total</th>
                <th className="p-2">Success</th>
                <th className="p-2">Failed</th>
                <th className="p-2">Avg Duration</th>
              </tr>
            </thead>
            <tbody>
              {ops.map((row: any) => (
                <tr key={row.tool} className="border-b" style={{ borderColor: "var(--border-color)" }}>
                  <td className="p-2 font-mono text-xs">{row.tool}</td>
                  <td className="p-2">{row.total}</td>
                  <td className="p-2 text-emerald-400">{row.success}</td>
                  <td className="p-2 text-red-400">{row.failed}</td>
                  <td className="p-2">{row.avgDurationMs != null ? `${row.avgDurationMs} ms` : "N/A"}</td>
                </tr>
              ))}
            </tbody>
          </table>
        )}
      </div>
    </div>
  );
};

export const StoragePage: React.FC = () => {
  const [data, setData] = useState<any>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    void (async () => {
      try {
        const res = await apiRequest("/admin/storage");
        setData(res.data);
      } catch (err: any) {
        setError(err?.message || "Failed to load storage overview");
      } finally {
        setLoading(false);
      }
    })();
  }, []);

  if (loading) return <LoadingSkeleton rows={4} />;
  if (error) return <ErrorBanner message={error} />;
  if (!data) return <EmptyState title="Data unavailable" />;

  const svc = data.service || {};
  const totals = data.totals || {};

  return (
    <div className="space-y-6">
      <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-4">
        <KpiCard label="Total Stored" value={formatBytes(totals.totalDocumentBytes)} sublabel={`${totals.totalDocuments ?? 0} uploaded docs`} />
        <KpiCard label="Allocated Quota" value={formatBytes(totals.totalUserQuotaBytes)} />
        <KpiCard label="Storage Driver" value={svc.driver?.toUpperCase() || "UNKNOWN"} sublabel={`Region: ${svc.region || "N/A"}`} />
        <KpiCard label="S3 Health" value={svc.reachable === true ? "ONLINE" : svc.configured ? "OFFLINE" : "LOCAL_ONLY"} />
      </div>

      <div
        className="rounded-xl border p-4 overflow-x-auto"
        style={{ backgroundColor: "var(--bg-card)", borderColor: "var(--border-color)" }}
      >
        <h3 className="text-sm font-semibold mb-3">Storage Usage by Plan</h3>
        <table className="w-full text-sm text-left">
          <thead>
            <tr className="border-b text-xs uppercase" style={{ borderColor: "var(--border-color)", color: "var(--text-secondary)" }}>
              <th className="p-2">Plan</th>
              <th className="p-2">Users</th>
              <th className="p-2">Used</th>
            </tr>
          </thead>
          <tbody>
            {(data.byPlan || []).map((p: any) => (
              <tr key={p.plan} className="border-b" style={{ borderColor: "var(--border-color)" }}>
                <td className="p-2 font-semibold">{p.plan}</td>
                <td className="p-2">{p.usersCount}</td>
                <td className="p-2">{formatBytes(p.usedBytes)}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </div>
  );
};

export const SystemHealthPage: React.FC = () => {
  const [data, setData] = useState<any>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  const load = async () => {
    setLoading(true);
    setError(null);
    try {
      const res = await apiRequest("/admin/system/health");
      setData(res.data);
    } catch (err: any) {
      setError(err?.message || "Failed to load system health");
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    void load();
  }, []);

  if (loading) return <LoadingSkeleton rows={6} />;
  if (error) return <ErrorBanner message={error} onRetry={() => void load()} />;

  return (
    <div className="space-y-4">
      <div className="flex justify-between items-center text-xs" style={{ color: "var(--text-secondary)" }}>
        <span>Last checked: {data?.checkedAt ? new Date(data.checkedAt).toLocaleString() : "N/A"}</span>
        <button
          onClick={() => void load()}
          className="px-3 py-1.5 rounded-lg font-semibold"
          style={{ backgroundColor: "var(--primary)", color: "#00130E" }}
        >
          Run Live Probes
        </button>
      </div>

      <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
        {(data?.services || []).map((svc: any) => (
          <div
            key={svc.name}
            className="rounded-xl border p-4 flex items-start justify-between gap-3"
            style={{ backgroundColor: "var(--bg-card)", borderColor: "var(--border-color)" }}
          >
            <div>
              <div className="font-semibold">{svc.name}</div>
              <div className="text-xs mt-1" style={{ color: "var(--text-secondary)" }}>
                {svc.details}
              </div>
              {svc.latencyMs != null && (
                <div className="text-xs mt-1 font-mono" style={{ color: "var(--accent)" }}>
                  Latency: {svc.latencyMs} ms
                </div>
              )}
            </div>
            <StatusBadge status={svc.status} />
          </div>
        ))}
      </div>
    </div>
  );
};
