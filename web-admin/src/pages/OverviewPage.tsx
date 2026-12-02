import React, { useEffect, useState } from "react";
import {
  Activity,
  Bot,
  CreditCard,
  FileCheck2,
  HardDrive,
  RefreshCw,
  Users,
} from "lucide-react";
import {
  Area,
  AreaChart,
  Bar,
  BarChart,
  CartesianGrid,
  ResponsiveContainer,
  Tooltip,
  XAxis,
  YAxis,
} from "recharts";
import { apiRequest, getApiBase } from "../api/client";
import {
  EmptyState,
  ErrorBanner,
  KpiCard,
  LoadingSkeleton,
  StatusBadge,
  formatBytes,
  formatInrFromPaise,
} from "../components/UiPrimitives";

export const OverviewPage: React.FC = () => {
  const [days, setDays] = useState<number>(30);
  const [data, setData] = useState<any>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [liveConnected, setLiveConnected] = useState(false);

  const load = async (selectedDays = days) => {
    setLoading(true);
    setError(null);
    try {
      const res = await apiRequest(`/admin/dashboard?days=${selectedDays}`);
      setData(res.data);
    } catch (err: any) {
      setError(err?.message || "Failed to load dashboard overview");
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    void load(days);
  }, [days]);

  // Real-time SSE updates using single-use short-lived ticket (no JWT in URL)
  useEffect(() => {
    if (days !== 30 || typeof EventSource === "undefined") return;

    let disposed = false;
    let es: EventSource | null = null;
    let reconnectTimer: ReturnType<typeof setTimeout> | null = null;

    const connect = async () => {
      if (disposed) return;
      try {
        const res = await apiRequest<{ data: { ticket: string } }>("/admin/stream-ticket", {
          method: "POST",
        });
        const ticket = res?.data?.ticket;
        if (disposed || !ticket) return;

        es = new EventSource(`${getApiBase()}/admin/stream?ticket=${encodeURIComponent(ticket)}`);
        es.addEventListener("snapshot", (ev: MessageEvent) => {
          try {
            const parsed = JSON.parse(ev.data);
            if (parsed?.overview) {
              setData(parsed.overview);
              setLiveConnected(true);
            }
          } catch {
            // Ignore malformed tick
          }
        });
        es.onerror = () => {
          setLiveConnected(false);
          es?.close();
          es = null;
          if (!disposed) {
            reconnectTimer = setTimeout(() => {
              void connect();
            }, 5000);
          }
        };
      } catch {
        setLiveConnected(false);
      }
    };

    void connect();

    return () => {
      disposed = true;
      if (reconnectTimer) clearTimeout(reconnectTimer);
      es?.close();
      setLiveConnected(false);
    };
  }, [days]);

  if (loading && !data) return <LoadingSkeleton rows={6} />;
  if (error && !data) return <ErrorBanner message={error} onRetry={() => void load()} />;
  if (!data) return <EmptyState title="Data unavailable" />;

  const kpis = data.kpis || {};
  const sys = data.system || {};
  const timeSeries = data.charts?.timeSeries || [];

  return (
    <div className="space-y-6">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div className="flex items-center gap-2 text-xs" style={{ color: "var(--text-secondary)" }}>
          <span
            className={`w-2 h-2 rounded-full ${liveConnected ? "bg-emerald-400 animate-pulse" : "bg-slate-400"}`}
          />
          <span>
            {liveConnected ? "Live SSE stream active" : "Polling"} • Last updated:{" "}
            {data.generatedAt ? new Date(data.generatedAt).toLocaleTimeString() : "N/A"}
          </span>
        </div>

        <div className="flex items-center gap-2">
          {[1, 7, 30, 90].map((d) => (
            <button
              key={d}
              onClick={() => setDays(d)}
              className="px-3 py-1.5 rounded-lg text-xs font-semibold border"
              style={{
                backgroundColor: days === d ? "var(--primary)" : "var(--bg-card)",
                borderColor: "var(--border-color)",
                color: days === d ? "#00130E" : "var(--text-main)",
              }}
            >
              {d === 1 ? "Today" : `${d}D`}
            </button>
          ))}
          <button
            onClick={() => void load()}
            className="p-1.5 rounded-lg border"
            style={{ backgroundColor: "var(--bg-card)", borderColor: "var(--border-color)" }}
            title="Refresh"
          >
            <RefreshCw className="w-4 h-4" />
          </button>
        </div>
      </div>

      <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-4">
        <KpiCard
          label="Total Users"
          value={kpis.totalUsers ?? 0}
          sublabel={`${kpis.activeUsers ?? 0} active • ${kpis.suspendedUsers ?? 0} suspended`}
          icon={<Users className="w-4 h-4" />}
        />
        <KpiCard
          label="Verified Revenue"
          value={formatInrFromPaise(kpis.verifiedRevenuePaise)}
          sublabel={`${kpis.successfulPayments ?? 0} captured • ${kpis.failedPayments ?? 0} failed`}
          icon={<CreditCard className="w-4 h-4" />}
        />
        <KpiCard
          label="Subscriptions"
          value={`${kpis.premiumSubscriptions ?? 0} Pro`}
          sublabel={`${kpis.freeSubscriptions ?? 0} Free • ${kpis.newRegistrations ?? 0} new users`}
          icon={<Activity className="w-4 h-4" />}
        />
        <KpiCard
          label="Storage & Docs"
          value={formatBytes(kpis.totalStorageBytes)}
          sublabel={`${kpis.totalDocuments ?? 0} docs • ${kpis.completedDocumentOps ?? 0} ops ok`}
          icon={<HardDrive className="w-4 h-4" />}
        />
      </div>

      <div className="grid grid-cols-1 sm:grid-cols-3 gap-4">
        <KpiCard
          label="AI Requests"
          value={kpis.aiRequests ?? 0}
          sublabel={`Ollama status: ${sys.aiStatus || "UNKNOWN"}`}
          icon={<Bot className="w-4 h-4" />}
        />
        <KpiCard
          label="Document Ops"
          value={kpis.completedDocumentOps ?? 0}
          sublabel={`${kpis.failedDocumentOps ?? 0} failed in range`}
          icon={<FileCheck2 className="w-4 h-4" />}
        />
        <div
          className="rounded-xl p-4 border flex flex-col justify-between"
          style={{ backgroundColor: "var(--bg-card)", borderColor: "var(--border-color)" }}
        >
          <span className="text-xs font-medium uppercase tracking-wider" style={{ color: "var(--text-secondary)" }}>
            System Availability
          </span>
          <div className="mt-2 flex flex-wrap gap-2">
            <StatusBadge status={`DB: ${sys.databaseStatus || "UNKNOWN"}`} />
            <StatusBadge status={`AI: ${sys.aiStatus || "UNKNOWN"}`} />
            <StatusBadge status={`S3: ${sys.storageStatus || "UNKNOWN"}`} />
          </div>
          <span className="mt-2 text-xs" style={{ color: "var(--text-secondary)" }}>
            Uptime: {sys.uptimeSeconds ?? 0}s ({sys.nodeVersion || "Node"})
          </span>
        </div>
      </div>

      <div className="grid grid-cols-1 lg:grid-cols-2 gap-6">
        <div
          className="rounded-xl p-4 border"
          style={{ backgroundColor: "var(--bg-card)", borderColor: "var(--border-color)" }}
        >
          <h3 className="text-sm font-semibold mb-4">User Registrations & AI Activity</h3>
          {timeSeries.length === 0 ? (
            <EmptyState title="No activity in selected range" subtitle="Real database events will appear here." />
          ) : (
            <div className="h-64">
              <ResponsiveContainer width="100%" height="100%">
                <AreaChart data={timeSeries}>
                  <CartesianGrid strokeDasharray="3 3" stroke="var(--border-color)" opacity={0.4} />
                  <XAxis dataKey="date" stroke="var(--text-secondary)" fontSize={11} />
                  <YAxis stroke="var(--text-secondary)" fontSize={11} />
                  <Tooltip />
                  <Area type="monotone" dataKey="registrations" stroke="#00C96B" fill="#00C96B" fillOpacity={0.25} />
                  <Area type="monotone" dataKey="aiRequests" stroke="#00E676" fill="#00E676" fillOpacity={0.15} />
                </AreaChart>
              </ResponsiveContainer>
            </div>
          )}
        </div>

        <div
          className="rounded-xl p-4 border"
          style={{ backgroundColor: "var(--bg-card)", borderColor: "var(--border-color)" }}
        >
          <h3 className="text-sm font-semibold mb-4">Verified Revenue (INR) & Document Ops</h3>
          {timeSeries.length === 0 ? (
            <EmptyState title="No transactions or ops in range" />
          ) : (
            <div className="h-64">
              <ResponsiveContainer width="100%" height="100%">
                <BarChart data={timeSeries}>
                  <CartesianGrid strokeDasharray="3 3" stroke="var(--border-color)" opacity={0.4} />
                  <XAxis dataKey="date" stroke="var(--text-secondary)" fontSize={11} />
                  <YAxis stroke="var(--text-secondary)" fontSize={11} />
                  <Tooltip />
                  <Bar dataKey="revenueInr" fill="#00C96B" radius={[4, 4, 0, 0]} />
                  <Bar dataKey="documentOps" fill="#00E676" radius={[4, 4, 0, 0]} />
                </BarChart>
              </ResponsiveContainer>
            </div>
          )}
        </div>
      </div>

      <div
        className="rounded-xl p-4 border"
        style={{ backgroundColor: "var(--bg-card)", borderColor: "var(--border-color)" }}
      >
        <h3 className="text-sm font-semibold mb-3">Recent Administrator Activity</h3>
        {(!data.recentActivity || data.recentActivity.length === 0) ? (
          <EmptyState title="No recent audit events" />
        ) : (
          <div className="overflow-x-auto">
            <table className="w-full text-sm text-left">
              <thead>
                <tr className="border-b text-xs uppercase" style={{ borderColor: "var(--border-color)", color: "var(--text-secondary)" }}>
                  <th className="py-2 pr-4">Actor</th>
                  <th className="py-2 pr-4">Action</th>
                  <th className="py-2 pr-4">Target</th>
                  <th className="py-2 pr-4">Result</th>
                  <th className="py-2">Time</th>
                </tr>
              </thead>
              <tbody>
                {data.recentActivity.map((log: any) => (
                  <tr key={log.id} className="border-b" style={{ borderColor: "var(--border-color)" }}>
                    <td className="py-2 pr-4">{log.actorEmail}</td>
                    <td className="py-2 pr-4 font-mono text-xs">{log.action}</td>
                    <td className="py-2 pr-4 text-xs" style={{ color: "var(--text-secondary)" }}>
                      {log.targetType || "-"} {log.targetId ? `(${log.targetId.slice(0, 8)})` : ""}
                    </td>
                    <td className="py-2 pr-4"><StatusBadge status={log.result} /></td>
                    <td className="py-2 text-xs" style={{ color: "var(--text-secondary)" }}>
                      {new Date(log.createdAt).toLocaleString()}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </div>
    </div>
  );
};
