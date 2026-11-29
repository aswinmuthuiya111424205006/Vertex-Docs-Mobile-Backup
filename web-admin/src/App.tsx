import React, { useMemo, useState } from "react";
import {
  Activity,
  Bell,
  Bot,
  CreditCard,
  FileBarChart2,
  HardDrive,
  LayoutDashboard,
  LifeBuoy,
  LogOut,
  Menu,
  Moon,
  Repeat,
  ScrollText,
  Settings,
  ShieldCheck,
  Sun,
  Users,
  X,
} from "lucide-react";
import { AuthProvider, useAuth } from "./context/AuthContext";
import { ThemeProvider, useTheme } from "./context/ThemeContext";
import { LoginPage } from "./pages/LoginPage";
import { OverviewPage } from "./pages/OverviewPage";
import { UsersPage } from "./pages/UsersPage";
import { PaymentsPage, SubscriptionsPage } from "./pages/FinancePages";
import {
  AiManagementPage,
  DocumentsAnalyticsPage,
  StoragePage,
  SystemHealthPage,
} from "./pages/OpsPages";
import {
  AuditLogsPage,
  NotificationsPage,
  RolesPage,
  SettingsPage,
  SupportPage,
} from "./pages/AdminOpsPages";
import { LoadingSkeleton } from "./components/UiPrimitives";

interface NavItem {
  id: string;
  label: string;
  permission: string;
  icon: React.ReactNode;
}

const NAV_ITEMS: NavItem[] = [
  { id: "overview", label: "Overview", permission: "DASHBOARD_VIEW", icon: <LayoutDashboard className="w-4 h-4" /> },
  { id: "users", label: "Users", permission: "USERS_VIEW", icon: <Users className="w-4 h-4" /> },
  { id: "subscriptions", label: "Subscriptions", permission: "SUBSCRIPTIONS_VIEW", icon: <Repeat className="w-4 h-4" /> },
  { id: "payments", label: "Payments", permission: "PAYMENTS_VIEW", icon: <CreditCard className="w-4 h-4" /> },
  { id: "ai", label: "AI Management", permission: "AI_VIEW", icon: <Bot className="w-4 h-4" /> },
  { id: "documents", label: "Document Analytics", permission: "DOCUMENTS_VIEW", icon: <FileBarChart2 className="w-4 h-4" /> },
  { id: "storage", label: "Storage", permission: "STORAGE_VIEW", icon: <HardDrive className="w-4 h-4" /> },
  { id: "notifications", label: "Notifications", permission: "NOTIFICATIONS_VIEW", icon: <Bell className="w-4 h-4" /> },
  { id: "support", label: "Support", permission: "SUPPORT_VIEW", icon: <LifeBuoy className="w-4 h-4" /> },
  { id: "health", label: "System Health", permission: "SYSTEM_HEALTH_VIEW", icon: <Activity className="w-4 h-4" /> },
  { id: "roles", label: "Admin Management", permission: "ROLES_VIEW", icon: <ShieldCheck className="w-4 h-4" /> },
  { id: "audit", label: "Audit Logs", permission: "AUDIT_LOGS_VIEW", icon: <ScrollText className="w-4 h-4" /> },
  { id: "settings", label: "Settings", permission: "SETTINGS_SELF_MANAGE", icon: <Settings className="w-4 h-4" /> },
];

const DashboardShell: React.FC = () => {
  const { user, loading, isAdmin, hasPermission, logout } = useAuth();
  const { theme, toggleTheme } = useTheme();
  const [activeTab, setActiveTab] = useState("overview");
  const [mobileNavOpen, setMobileNavOpen] = useState(false);

  const visibleNav = useMemo(
    () => NAV_ITEMS.filter((item) => hasPermission(item.permission)),
    [user]
  );

  if (loading) {
    return (
      <div className="min-h-screen p-8">
        <LoadingSkeleton rows={5} />
      </div>
    );
  }

  if (!user) {
    return <LoginPage />;
  }

  // Standard USER signed in through the unified login screen: never expose admin screens
  if (!isAdmin) {
    return (
      <div className="min-h-screen flex items-center justify-center p-6">
        <div
          className="max-w-md w-full rounded-2xl border p-6 space-y-4"
          style={{ backgroundColor: "var(--bg-secondary)", borderColor: "var(--border-color)" }}
        >
          <h1 className="text-xl font-bold">JM Vertex Docs Account</h1>
          <p className="text-sm" style={{ color: "var(--text-secondary)" }}>
            Signed in as <strong>{user.email}</strong> (Role: {user.role}).
          </p>
          <p className="text-sm" style={{ color: "var(--text-secondary)" }}>
            Your account does not have administrator permissions for the Control Center. Use the JM Vertex Docs mobile app for document tools and AI assistant features.
          </p>
          <button
            onClick={() => void logout()}
            className="w-full py-2 rounded-xl font-semibold text-sm border"
            style={{ borderColor: "var(--border-color)" }}
          >
            Sign Out
          </button>
        </div>
      </div>
    );
  }

  const currentTab = visibleNav.find((n) => n.id === activeTab) ? activeTab : visibleNav[0]?.id || "overview";

  const renderPage = () => {
    switch (currentTab) {
      case "overview": return <OverviewPage />;
      case "users": return <UsersPage />;
      case "subscriptions": return <SubscriptionsPage />;
      case "payments": return <PaymentsPage />;
      case "ai": return <AiManagementPage />;
      case "documents": return <DocumentsAnalyticsPage />;
      case "storage": return <StoragePage />;
      case "notifications": return <NotificationsPage />;
      case "support": return <SupportPage />;
      case "health": return <SystemHealthPage />;
      case "roles": return <RolesPage />;
      case "audit": return <AuditLogsPage />;
      case "settings": return <SettingsPage />;
      default: return <OverviewPage />;
    }
  };

  return (
    <div className="min-h-screen flex" style={{ backgroundColor: "var(--bg-main)", color: "var(--text-main)" }}>
      <aside
        className={`fixed inset-y-0 left-0 z-40 w-64 border-r flex flex-col transition-transform lg:static lg:translate-x-0 ${
          mobileNavOpen ? "translate-x-0" : "-translate-x-full"
        }`}
        style={{ backgroundColor: "var(--bg-secondary)", borderColor: "var(--border-color)" }}
      >
        <div className="p-4 border-b flex items-center justify-between" style={{ borderColor: "var(--border-color)" }}>
          <div className="flex items-center gap-2.5">
            <div
              className="w-8 h-8 rounded-lg flex items-center justify-center"
              style={{ backgroundColor: "var(--primary)", color: "#00130E" }}
            >
              <ShieldCheck className="w-5 h-5" />
            </div>
            <div>
              <div className="font-bold text-sm">Vertex Docs</div>
              <div className="text-[11px]" style={{ color: "var(--text-secondary)" }}>
                Control Center
              </div>
            </div>
          </div>
          <button onClick={() => setMobileNavOpen(false)} className="lg:hidden">
            <X className="w-5 h-5" />
          </button>
        </div>

        <nav className="flex-1 p-3 space-y-1 overflow-y-auto">
          {visibleNav.map((item) => {
            const active = item.id === currentTab;
            return (
              <button
                key={item.id}
                onClick={() => {
                  setActiveTab(item.id);
                  setMobileNavOpen(false);
                }}
                className="w-full flex items-center gap-3 px-3 py-2.5 rounded-xl text-sm font-medium transition-colors text-left"
                style={{
                  backgroundColor: active ? "var(--primary)" : "transparent",
                  color: active ? "#00130E" : "var(--text-secondary)",
                }}
              >
                {item.icon}
                <span>{item.label}</span>
              </button>
            );
          })}
        </nav>

        <div className="p-3 border-t text-xs" style={{ borderColor: "var(--border-color)", color: "var(--text-secondary)" }}>
          <div className="truncate font-semibold" style={{ color: "var(--text-main)" }}>
            {user.email}
          </div>
          <div className="font-mono mt-0.5">{user.role}</div>
        </div>
      </aside>

      <div className="flex-1 flex flex-col min-w-0">
        <header
          className="h-16 border-b px-4 lg:px-6 flex items-center justify-between gap-4"
          style={{ backgroundColor: "var(--bg-secondary)", borderColor: "var(--border-color)" }}
        >
          <div className="flex items-center gap-3">
            <button onClick={() => setMobileNavOpen(true)} className="lg:hidden p-1.5 rounded-lg border" style={{ borderColor: "var(--border-color)" }}>
              <Menu className="w-5 h-5" />
            </button>
            <h1 className="text-lg font-bold">
              {visibleNav.find((n) => n.id === currentTab)?.label || "Control Center"}
            </h1>
          </div>

          <div className="flex items-center gap-2">
            <button
              onClick={toggleTheme}
              aria-label="Toggle theme"
              className="p-2 rounded-xl border"
              style={{ backgroundColor: "var(--bg-card)", borderColor: "var(--border-color)" }}
            >
              {theme === "dark" ? <Sun className="w-4 h-4" /> : <Moon className="w-4 h-4" />}
            </button>
            <button
              onClick={() => void logout()}
              className="flex items-center gap-1.5 px-3 py-2 rounded-xl border text-xs font-semibold"
              style={{ backgroundColor: "var(--bg-card)", borderColor: "var(--border-color)" }}
            >
              <LogOut className="w-4 h-4" />
              <span className="hidden sm:inline">Logout</span>
            </button>
          </div>
        </header>

        <main className="flex-1 p-4 lg:p-6 overflow-y-auto">{renderPage()}</main>
      </div>
    </div>
  );
};

export function App() {
  return (
    <ThemeProvider>
      <AuthProvider>
        <DashboardShell />
      </AuthProvider>
    </ThemeProvider>
  );
}

export default App;
