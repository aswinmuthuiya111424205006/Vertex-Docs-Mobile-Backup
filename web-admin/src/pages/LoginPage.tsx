import React, { useState } from "react";
import {
  AlertCircle,
  Clock,
  Eye,
  EyeOff,
  FileText,
  Loader2,
  Lock,
  Mail,
  Moon,
  Shield,
  Sun,
  WifiOff,
} from "lucide-react";
import { ApiError } from "../api/client";
import { useAuth } from "../context/AuthContext";
import { useTheme } from "../context/ThemeContext";

function formatLoginError(err: unknown): {
  title: string;
  message: string;
  kind: "rate_limit" | "network" | "auth";
} {
  if (err instanceof ApiError) {
    if (err.status === 429) {
      return {
        kind: "rate_limit",
        title: "Login Temporarily Rate-Limited",
        message: err.message || "Too many login attempts for this account. Please try again after 15 minutes.",
      };
    }
    if (err.status >= 500) {
      return {
        kind: "network",
        title: "Backend Service Unavailable",
        message: "JM Vertex Docs authentication service is temporarily unavailable. Please try again shortly.",
      };
    }
    return {
      kind: "auth",
      title: "Sign In Failed",
      message: err.message || "Invalid email or password.",
    };
  }

  const rawMsg = (err as any)?.message ? String((err as any).message) : "";
  if (
    rawMsg.toLowerCase().includes("failed to fetch") ||
    rawMsg.toLowerCase().includes("network")
  ) {
    return {
      kind: "network",
      title: "Network Connection Error",
      message: "Unable to reach the JM Vertex Docs server. Please verify your internet connection.",
    };
  }

  return {
    kind: "auth",
    title: "Sign In Failed",
    message: rawMsg || "Invalid email or password.",
  };
}

export const LoginPage: React.FC = () => {
  const { login } = useAuth();
  const { theme, toggleTheme } = useTheme();
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [showPassword, setShowPassword] = useState(false);
  const [submitting, setSubmitting] = useState(false);
  const [errorInfo, setErrorInfo] = useState<{
    title: string;
    message: string;
    kind: "rate_limit" | "network" | "auth";
  } | null>(null);

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setErrorInfo(null);
    setSubmitting(true);
    try {
      await login(email, password);
    } catch (err) {
      setErrorInfo(formatLoginError(err));
    } finally {
      setSubmitting(false);
    }
  };

  const isDark = theme === "dark";

  return (
    <div
      className="min-h-screen w-full flex flex-col justify-center items-center px-4 py-6 relative overflow-hidden transition-colors duration-200"
      style={{ backgroundColor: "var(--bg-main)" }}
    >
      {/* Subtle atmospheric green glow matching JM Vertex Docs mobile branding */}
      <div
        aria-hidden="true"
        className="pointer-events-none absolute -top-32 left-1/2 -translate-x-1/2 w-[560px] h-[320px] rounded-full blur-3xl opacity-25"
        style={{
          background:
            "radial-gradient(circle, rgba(0,201,107,0.45) 0%, rgba(0,201,107,0) 70%)",
        }}
      />

      {/* Top Bar Controls (Theme Switcher) */}
      <div className="absolute top-4 right-5 z-10 flex items-center gap-2">
        <button
          type="button"
          onClick={toggleTheme}
          aria-label="Toggle theme"
          className="flex items-center gap-2 px-3 py-2 rounded-xl border text-xs font-semibold transition-all hover:opacity-90 cursor-pointer"
          style={{
            backgroundColor: "var(--bg-card)",
            borderColor: "var(--border-color)",
            color: "var(--text-main)",
          }}
        >
          {isDark ? <Sun className="w-4 h-4 text-[#00E676]" /> : <Moon className="w-4 h-4 text-[#00A859]" />}
          <span>{isDark ? "Light Mode" : "Dark Mode"}</span>
        </button>
      </div>

      {/* Centered Desktop & Mobile Container (fits 1280x720+ cleanly without scroll) */}
      <div className="w-full max-w-[460px] relative z-10">
        {/* Android VertexLogo Replication */}
        <div className="flex flex-col items-center text-center mb-5">
          <div
            className="relative w-[60px] h-[60px] rounded-[17px] flex items-center justify-center mb-3.5 transition-transform duration-200 hover:scale-[1.03]"
            style={{
              background: "linear-gradient(135deg, #00C96B 0%, #008F4C 100%)",
              border: "1.5px solid rgba(255, 255, 255, 0.22)",
              boxShadow: "0 10px 26px rgba(0, 201, 107, 0.32)",
            }}
          >
            <FileText className="w-7 h-7 text-white/95" />
            <span
              className="absolute bottom-2 right-2 w-5 h-5 rounded-full flex items-center justify-center border-[1.5px] border-white"
              style={{ backgroundColor: "#00130E" }}
            >
              <Shield className="w-2.5 h-2.5 text-[#00E676]" />
            </span>
          </div>

          <h1
            className="text-[23px] font-extrabold tracking-[-0.025em] leading-tight"
            style={{ color: "var(--text-main)" }}
          >
            Welcome to Vertex Docs
          </h1>
          <p
            className="mt-1 text-[13.5px] font-medium"
            style={{ color: "var(--text-secondary)" }}
          >
            Secure on-device &amp; cloud document intelligence
          </p>
        </div>

        {/* Main Card Container matching Flutter Card */}
        <div
          className="rounded-3xl border px-6 py-6 sm:px-7 sm:py-7 transition-colors duration-200"
          style={{
            backgroundColor: "var(--bg-secondary)",
            borderColor: "var(--border-color)",
            boxShadow: isDark
              ? "0 16px 40px rgba(0, 0, 0, 0.45)"
              : "0 12px 32px rgba(16, 22, 56, 0.08)",
          }}
        >
          {errorInfo && (
            <div
              role="alert"
              className="mb-4 rounded-2xl border p-3.5 flex items-start gap-3 text-left"
              style={{
                backgroundColor:
                  errorInfo.kind === "rate_limit"
                    ? "rgba(245, 158, 11, 0.12)"
                    : "rgba(239, 68, 68, 0.12)",
                borderColor:
                  errorInfo.kind === "rate_limit"
                    ? "rgba(245, 158, 11, 0.4)"
                    : "rgba(239, 68, 68, 0.4)",
              }}
            >
              {errorInfo.kind === "rate_limit" ? (
                <Clock className="w-5 h-5 text-amber-400 shrink-0 mt-0.5" />
              ) : errorInfo.kind === "network" ? (
                <WifiOff className="w-5 h-5 text-red-400 shrink-0 mt-0.5" />
              ) : (
                <AlertCircle className="w-5 h-5 text-red-400 shrink-0 mt-0.5" />
              )}
              <div className="min-w-0">
                <div
                  className="text-xs font-bold"
                  style={{
                    color: errorInfo.kind === "rate_limit" ? "#fbbf24" : "#f87171",
                  }}
                >
                  {errorInfo.title}
                </div>
                <div
                  className="text-xs mt-0.5 leading-relaxed"
                  style={{ color: "var(--text-main)" }}
                >
                  {errorInfo.message}
                </div>
              </div>
            </div>
          )}

          <form onSubmit={handleSubmit} className="space-y-4">
            <div>
              <label
                htmlFor="login-email"
                className="block text-xs font-semibold mb-1.5"
                style={{ color: "var(--text-secondary)" }}
              >
                Email Address
              </label>
              <div className="relative">
                <Mail
                  className="w-4 h-4 absolute left-3.5 top-1/2 -translate-y-1/2 pointer-events-none"
                  style={{ color: "var(--text-secondary)" }}
                />
                <input
                  id="login-email"
                  type="email"
                  required
                  autoComplete="email"
                  value={email}
                  onChange={(e) => setEmail(e.target.value)}
                  placeholder="name@example.com"
                  className="w-full pl-10 pr-4 py-3 rounded-2xl border text-sm outline-none transition-all focus:ring-2 focus:ring-[#00C96B]/40"
                  style={{
                    backgroundColor: "var(--bg-card)",
                    borderColor: "var(--border-color)",
                    color: "var(--text-main)",
                  }}
                />
              </div>
            </div>

            <div>
              <label
                htmlFor="login-password"
                className="block text-xs font-semibold mb-1.5"
                style={{ color: "var(--text-secondary)" }}
              >
                Password
              </label>
              <div className="relative">
                <Lock
                  className="w-4 h-4 absolute left-3.5 top-1/2 -translate-y-1/2 pointer-events-none"
                  style={{ color: "var(--text-secondary)" }}
                />
                <input
                  id="login-password"
                  type={showPassword ? "text" : "password"}
                  required
                  minLength={6}
                  autoComplete="current-password"
                  value={password}
                  onChange={(e) => setPassword(e.target.value)}
                  placeholder="Enter your password"
                  className="w-full pl-10 pr-11 py-3 rounded-2xl border text-sm outline-none transition-all focus:ring-2 focus:ring-[#00C96B]/40"
                  style={{
                    backgroundColor: "var(--bg-card)",
                    borderColor: "var(--border-color)",
                    color: "var(--text-main)",
                  }}
                />
                <button
                  type="button"
                  onClick={() => setShowPassword((prev) => !prev)}
                  aria-label={showPassword ? "Hide password" : "Show password"}
                  className="absolute right-3 top-1/2 -translate-y-1/2 p-1 rounded-lg transition-opacity hover:opacity-80 cursor-pointer"
                  style={{ color: "var(--text-secondary)" }}
                >
                  {showPassword ? <EyeOff className="w-4 h-4" /> : <Eye className="w-4 h-4" />}
                </button>
              </div>
            </div>

            <button
              type="submit"
              disabled={submitting}
              className="w-full h-[50px] rounded-2xl font-bold text-sm tracking-wide flex items-center justify-center gap-2 transition-all hover:brightness-105 active:scale-[0.99] disabled:opacity-60 cursor-pointer mt-2"
              style={{
                background: "linear-gradient(90deg, #00C96B 0%, #00A859 100%)",
                color: "#00130E",
                boxShadow: "0 8px 20px rgba(0, 201, 107, 0.28)",
              }}
            >
              {submitting ? (
                <>
                  <Loader2 className="w-4 h-4 animate-spin" />
                  <span>Signing in...</span>
                </>
              ) : (
                <span>Sign In</span>
              )}
            </button>
          </form>

          <div
            className="mt-5 pt-4 border-t flex items-center justify-between text-[11px]"
            style={{ borderColor: "var(--border-color)", color: "var(--text-secondary)" }}
          >
            <span>JM Vertex Docs Unified Access</span>
            <span className="font-semibold" style={{ color: "var(--primary)" }}>
              JWT &amp; RBAC Protected
            </span>
          </div>
        </div>
      </div>
    </div>
  );
};
