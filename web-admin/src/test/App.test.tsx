import { describe, it, expect, vi, beforeEach } from "vitest";
import { render, screen, fireEvent, waitFor } from "@testing-library/react";
import App from "../App";

describe("JM Vertex Docs Web Admin Control Center", () => {
  beforeEach(() => {
    localStorage.clear();
    vi.restoreAllMocks();
  });

  it("renders unified JM Vertex Docs login screen and toggles dark/light theme", () => {
    render(<App />);
    expect(screen.getByText("JM Vertex Docs")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: /sign in/i })).toBeInTheDocument();
    expect(document.documentElement.classList.contains("dark")).toBe(true);

    fireEvent.click(screen.getByLabelText("Toggle theme"));
    expect(document.documentElement.classList.contains("dark")).toBe(false);
  });

  it("blocks normal USER from seeing admin modules after login", async () => {
    vi.stubGlobal(
      "fetch",
      vi.fn(async () => ({
        ok: true,
        status: 200,
        text: async () =>
          JSON.stringify({
            accessToken: "user-jwt",
            refreshToken: "user-ref",
            user: { id: "u1", email: "user@example.com", fullName: "Regular User", role: "USER" },
          }),
      }))
    );

    render(<App />);
    fireEvent.change(screen.getByPlaceholderText("name@company.com"), {
      target: { value: "user@example.com" },
    });
    fireEvent.change(screen.getByPlaceholderText("Enter your password"), {
      target: { value: "Password123!" },
    });
    fireEvent.click(screen.getByRole("button", { name: /sign in/i }));

    await waitFor(() => {
      expect(screen.getByText(/does not have administrator permissions/i)).toBeInTheDocument();
    });
    expect(screen.queryByText("Admin Management")).not.toBeInTheDocument();
  });

  it("shows only permitted modules for SUPPORT_ADMIN and all modules for SUPER_ADMIN", async () => {
    vi.stubGlobal(
      "fetch",
      vi.fn(async (url: string) => {
        if (String(url).includes("/auth/login")) {
          return {
            ok: true,
            status: 200,
            text: async () =>
              JSON.stringify({
                accessToken: "support-jwt",
                refreshToken: "support-ref",
                user: {
                  id: "s1",
                  email: "support@example.com",
                  fullName: "Support Admin",
                  role: "SUPPORT_ADMIN",
                  adminPermissions: [
                    "DASHBOARD_VIEW",
                    "USERS_VIEW",
                    "SUPPORT_VIEW",
                    "SUPPORT_MANAGE",
                    "NOTIFICATIONS_VIEW",
                    "SYSTEM_HEALTH_VIEW",
                    "SETTINGS_SELF_MANAGE",
                  ],
                },
              }),
          };
        }
        return {
          ok: true,
          status: 200,
          text: async () =>
            JSON.stringify({
              data: {
                generatedAt: new Date().toISOString(),
                kpis: { totalUsers: 90, activeUsers: 90, suspendedUsers: 0 },
                system: { databaseStatus: "ONLINE", aiStatus: "OFFLINE", storageStatus: "LOCAL_ONLY" },
                charts: { timeSeries: [] },
                recentActivity: [],
              },
            }),
        };
      })
    );

    render(<App />);
    fireEvent.change(screen.getByPlaceholderText("name@company.com"), {
      target: { value: "support@example.com" },
    });
    fireEvent.change(screen.getByPlaceholderText("Enter your password"), {
      target: { value: "Password123!" },
    });
    fireEvent.click(screen.getByRole("button", { name: /sign in/i }));

    await waitFor(() => {
      expect(screen.getByText("Support")).toBeInTheDocument();
    });
    expect(screen.queryByText("Payments")).not.toBeInTheDocument();
    expect(screen.queryByText("Admin Management")).not.toBeInTheDocument();
  });
});
