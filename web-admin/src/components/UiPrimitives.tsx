import React from "react";
import { AlertCircle, CheckCircle2, Info, Loader2 } from "lucide-react";

export function formatBytes(bytes: number | string | undefined | null): string {
  const n = Number(bytes || 0);
  if (!Number.isFinite(n) || n <= 0) return "0 B";
  const units = ["B", "KB", "MB", "GB", "TB"];
  const idx = Math.min(units.length - 1, Math.floor(Math.log(n) / Math.log(1024)));
  return `${(n / Math.pow(1024, idx)).toFixed(idx === 0 ? 0 : 1)} ${units[idx]}`;
}

export function formatInrFromPaise(paise: number | undefined | null): string {
  const inr = Number(paise || 0) / 100;
  return new Intl.NumberFormat("en-IN", {
    style: "currency",
    currency: "INR",
    maximumFractionDigits: 2,
  }).format(inr);
}

export const KpiCard: React.FC<{
  label: string;
  value: string | number;
  sublabel?: string;
  icon?: React.ReactNode;
}> = ({ label, value, sublabel, icon }) => (
  <div
    className="rounded-xl p-4 border transition-colors"
    style={{
      backgroundColor: "var(--bg-card)",
      borderColor: "var(--border-color)",
    }}
  >
    <div className="flex items-center justify-between gap-2">
      <span className="text-xs font-medium uppercase tracking-wider" style={{ color: "var(--text-secondary)" }}>
        {label}
      </span>
      {icon && <span style={{ color: "var(--primary)" }}>{icon}</span>}
    </div>
    <div className="mt-2 text-2xl font-bold" style={{ color: "var(--text-main)" }}>
      {value}
    </div>
    {sublabel && (
      <div className="mt-1 text-xs" style={{ color: "var(--text-secondary)" }}>
        {sublabel}
      </div>
    )}
  </div>
);

export const StatusBadge: React.FC<{ status: string }> = ({ status }) => {
  const upper = (status || "UNKNOWN").toUpperCase();
  let bg = "rgba(148, 163, 184, 0.18)";
  let fg = "#94a3b8";

  if (["ONLINE", "ACTIVE", "CAPTURED", "SUCCESS", "COMPLETED", "PUBLISHED", "RESOLVED", "GRANTED"].includes(upper)) {
    bg = "rgba(0, 201, 107, 0.18)";
    fg = "#00e676";
  } else if (["DEGRADED", "PENDING", "IN_PROGRESS", "SCHEDULED", "WARNING", "CONFIGURED", "LOCAL_ONLY"].includes(upper)) {
    bg = "rgba(245, 158, 11, 0.18)";
    fg = "#fbbf24";
  } else if (["OFFLINE", "FAILED", "SUSPENDED", "EXPIRED", "CANCELLED", "DENIED", "URGENT", "HIGH", "CRITICAL", "REFUNDED"].includes(upper)) {
    bg = "rgba(239, 68, 68, 0.18)";
    fg = "#f87171";
  }

  return (
    <span
      className="inline-flex items-center px-2.5 py-0.5 rounded-full text-xs font-semibold"
      style={{ backgroundColor: bg, color: fg }}
    >
      {upper}
    </span>
  );
};

export const LoadingSkeleton: React.FC<{ rows?: number }> = ({ rows = 4 }) => (
  <div className="space-y-3 animate-pulse">
    {Array.from({ length: rows }).map((_, i) => (
      <div
        key={i}
        className="h-14 rounded-xl border"
        style={{
          backgroundColor: "var(--bg-card)",
          borderColor: "var(--border-color)",
          opacity: 0.65,
        }}
      />
    ))}
  </div>
);

export const EmptyState: React.FC<{ title: string; subtitle?: string }> = ({ title, subtitle }) => (
  <div
    className="rounded-xl border p-8 text-center"
    style={{ backgroundColor: "var(--bg-card)", borderColor: "var(--border-color)" }}
  >
    <Info className="w-8 h-8 mx-auto mb-2" style={{ color: "var(--text-secondary)" }} />
    <p className="font-semibold" style={{ color: "var(--text-main)" }}>
      {title}
    </p>
    {subtitle && (
      <p className="text-sm mt-1" style={{ color: "var(--text-secondary)" }}>
        {subtitle}
      </p>
    )}
  </div>
);

export const ErrorBanner: React.FC<{ message: string; onRetry?: () => void }> = ({
  message,
  onRetry,
}) => (
  <div className="rounded-xl border border-red-500/40 bg-red-500/10 p-4 flex items-center justify-between gap-4">
    <div className="flex items-center gap-3 text-red-400 text-sm">
      <AlertCircle className="w-5 h-5 shrink-0" />
      <span>{message}</span>
    </div>
    {onRetry && (
      <button
        onClick={onRetry}
        className="px-3 py-1.5 rounded-lg text-xs font-semibold bg-red-500/20 text-red-300 hover:bg-red-500/30"
      >
        Retry
      </button>
    )}
  </div>
);

export const SuccessBanner: React.FC<{ message: string }> = ({ message }) => (
  <div className="rounded-xl border border-emerald-500/40 bg-emerald-500/10 p-3 flex items-center gap-2 text-emerald-400 text-sm">
    <CheckCircle2 className="w-4 h-4 shrink-0" />
    <span>{message}</span>
  </div>
);

export const ConfirmModal: React.FC<{
  open: boolean;
  title: string;
  description: string;
  confirmLabel?: string;
  danger?: boolean;
  loading?: boolean;
  children?: React.ReactNode;
  onConfirm: () => void;
  onCancel: () => void;
}> = ({
  open,
  title,
  description,
  confirmLabel = "Confirm",
  danger = false,
  loading = false,
  children,
  onConfirm,
  onCancel,
}) => {
  if (!open) return null;
  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/60 p-4">
      <div
        className="w-full max-w-md rounded-2xl border p-6 shadow-2xl"
        style={{ backgroundColor: "var(--bg-secondary)", borderColor: "var(--border-color)" }}
      >
        <h3 className="text-lg font-bold" style={{ color: "var(--text-main)" }}>
          {title}
        </h3>
        <p className="mt-2 text-sm" style={{ color: "var(--text-secondary)" }}>
          {description}
        </p>
        {children && <div className="mt-4">{children}</div>}
        <div className="mt-6 flex justify-end gap-3">
          <button
            type="button"
            onClick={onCancel}
            disabled={loading}
            className="px-4 py-2 rounded-lg text-sm font-medium border"
            style={{ borderColor: "var(--border-color)", color: "var(--text-secondary)" }}
          >
            Cancel
          </button>
          <button
            type="button"
            onClick={onConfirm}
            disabled={loading}
            className="px-4 py-2 rounded-lg text-sm font-semibold text-white flex items-center gap-2"
            style={{ backgroundColor: danger ? "#dc2626" : "var(--primary)" }}
          >
            {loading && <Loader2 className="w-4 h-4 animate-spin" />}
            {confirmLabel}
          </button>
        </div>
      </div>
    </div>
  );
};
