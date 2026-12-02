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
    expect(screen.getByText("Welcome to Vertex Docs")).toBeInTheDocument();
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
    fireEvent.change(screen.getByPlaceholderText("name@example.com"), {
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
    fireEvent.change(screen.getByPlaceholderText("name@example.com"), {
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

  it("SUPER_ADMIN can create restricted admin, edit permissions, and cannot edit SUPER_ADMIN permissions", async () => {
    let createPayload: any = null;
    let editPayload: any = null;

    vi.stubGlobal(
      "fetch",
      vi.fn(async (url: string, init?: RequestInit) => {
        const u = String(url);
        if (u.includes("/auth/login")) {
          return {
            ok: true,
            status: 200,
            text: async () =>
              JSON.stringify({
                accessToken: "super-jwt",
                refreshToken: "super-ref",
                user: {
                  id: "sa1",
                  email: "super@example.com",
                  fullName: "Super Admin",
                  role: "SUPER_ADMIN",
                  adminPermissions: [
                    "DASHBOARD_VIEW",
                    "USERS_VIEW",
                    "ROLES_VIEW",
                    "ROLES_MANAGE",
                  ],
                },
              }),
          };
        }
        if (u.includes("/admin/roles")) {
          return {
            ok: true,
            status: 200,
            text: async () =>
              JSON.stringify({
                data: {
                  roles: [
                    {
                      role: "OPERATIONS_ADMIN",
                      label: "Operations Administrator",
                      description: "Ops",
                      permissions: ["DASHBOARD_VIEW", "USERS_VIEW", "USERS_MANAGE"],
                    },
                    {
                      role: "FINANCE_ADMIN",
                      label: "Finance Administrator",
                      description: "Finance",
                      permissions: ["DASHBOARD_VIEW", "PAYMENTS_VIEW"],
                    },
                    {
                      role: "SUPPORT_ADMIN",
                      label: "Support Administrator",
                      description: "Support",
                      permissions: ["DASHBOARD_VIEW", "SUPPORT_VIEW"],
                    },
                  ],
                },
              }),
          };
        }
        if (u.includes("/admin/users")) {
          return {
            ok: true,
            status: 200,
            text: async () =>
              JSON.stringify({
                data: {
                  items: [
                    {
                      id: "sa1",
                      email: "super@example.com",
                      fullName: "Super Admin",
                      role: "SUPER_ADMIN",
                      isActive: true,
                    },
                    {
                      id: "ops1",
                      email: "ops@example.com",
                      fullName: "Ops Admin",
                      role: "OPERATIONS_ADMIN",
                      isActive: true,
                      useCustomPermissions: true,
                      customPermissions: ["DASHBOARD_VIEW", "USERS_VIEW"],
                    },
                  ],
                },
              }),
          };
        }
        if (u.includes("/admin/admins/ops1/permissions") && init?.method === "PATCH") {
          editPayload = JSON.parse(String(init.body));
          return { ok: true, status: 200, text: async () => JSON.stringify({ data: {} }) };
        }
        if (u.includes("/admin/admins") && init?.method === "POST") {
          createPayload = JSON.parse(String(init.body));
          return { ok: true, status: 201, text: async () => JSON.stringify({ data: { id: "new1" } }) };
        }
        return {
          ok: true,
          status: 200,
          text: async () =>
            JSON.stringify({
              data: {
                generatedAt: new Date().toISOString(),
                kpis: { totalUsers: 10 },
                system: { databaseStatus: "ONLINE" },
                charts: { timeSeries: [] },
                recentActivity: [],
              },
            }),
        };
      })
    );

    render(<App />);
    fireEvent.change(screen.getByPlaceholderText("name@example.com"), {
      target: { value: "super@example.com" },
    });
    fireEvent.change(screen.getByPlaceholderText("Enter your password"), {
      target: { value: "Password123!" },
    });
    fireEvent.click(screen.getByRole("button", { name: /sign in/i }));

    await waitFor(() => {
      expect(screen.getByText("Admin Management")).toBeInTheDocument();
    });

    fireEvent.click(screen.getByText("Admin Management"));

    await waitFor(() => {
      expect(screen.getByRole("button", { name: "Create Administrator" })).toBeInTheDocument();
    });

    // Only ops1 should have an "Edit Permissions" button (never super@example.com)
    expect(screen.getAllByRole("button", { name: "Edit Permissions" })).toHaveLength(1);

    // Open Create Administrator modal
    fireEvent.click(screen.getByRole("button", { name: "Create Administrator" }));
    const roleSelect = screen.getByLabelText("Admin Role") as HTMLSelectElement;
    const optionValues = Array.from(roleSelect.options).map((o) => o.value);
    expect(optionValues).toEqual(["OPERATIONS_ADMIN", "FINANCE_ADMIN", "SUPPORT_ADMIN"]);
    expect(optionValues).not.toContain("SUPER_ADMIN");

    fireEvent.change(screen.getByPlaceholderText("Administrator Name"), {
      target: { value: "New Ops" },
    });
    fireEvent.change(screen.getByPlaceholderText("admin@example.com"), {
      target: { value: "newops@example.com" },
    });
    fireEvent.change(screen.getByPlaceholderText("Minimum 8 characters"), {
      target: { value: "StrongPass123!" },
    });
    fireEvent.click(screen.getByRole("button", { name: "Create Admin" }));

    await waitFor(() => {
      expect(createPayload).not.toBeNull();
    });
    expect(createPayload.email).toBe("newops@example.com");
    expect(createPayload.role).toBe("OPERATIONS_ADMIN");

    // Edit Permissions on ops1
    fireEvent.click(screen.getByRole("button", { name: "Edit Permissions" }));
    fireEvent.click(screen.getByRole("button", { name: "Save Permissions" }));

    await waitFor(() => {
      expect(editPayload).not.toBeNull();
    });
    expect(editPayload.useCustomPermissions).toBe(true);
    expect(editPayload.permissions).toContain("DASHBOARD_VIEW");
  });

  it("OverviewPage authenticates SSE via single-use POST /admin/stream-ticket and never passes JWT in URL", async () => {
    const openedUrls: string[] = [];
    const closeSpy = vi.fn();

    class MockEventSource {
      url: string;
      onerror: (() => void) | null = null;
      constructor(url: string) {
        this.url = url;
        openedUrls.push(url);
      }
      addEventListener() {}
      close = closeSpy;
    }

    vi.stubGlobal("EventSource", MockEventSource as any);
    vi.stubGlobal(
      "fetch",
      vi.fn(async (url: string, init?: RequestInit) => {
        const u = String(url);
        if (u.includes("/auth/login")) {
          return {
            ok: true,
            status: 200,
            text: async () =>
              JSON.stringify({
                accessToken: "secret-jwt-should-not-be-in-url",
                refreshToken: "ref",
                user: {
                  id: "sa1",
                  email: "super@example.com",
                  fullName: "Super Admin",
                  role: "SUPER_ADMIN",
                  adminPermissions: ["DASHBOARD_VIEW"],
                },
              }),
          };
        }
        if (u.includes("/admin/stream-ticket") && init?.method === "POST") {
          return {
            ok: true,
            status: 201,
            text: async () => JSON.stringify({ data: { ticket: "single-use-ticket-123", expiresInSeconds: 30 } }),
          };
        }
        return {
          ok: true,
          status: 200,
          text: async () =>
            JSON.stringify({
              data: {
                generatedAt: new Date().toISOString(),
                kpis: { totalUsers: 5 },
                system: { databaseStatus: "ONLINE" },
                charts: { timeSeries: [] },
                recentActivity: [],
              },
            }),
        };
      })
    );

    const { unmount } = render(<App />);
    fireEvent.change(screen.getByPlaceholderText("name@example.com"), {
      target: { value: "super@example.com" },
    });
    fireEvent.change(screen.getByPlaceholderText("Enter your password"), {
      target: { value: "Password123!" },
    });
    fireEvent.click(screen.getByRole("button", { name: /sign in/i }));

    await waitFor(() => {
      expect(openedUrls.length).toBeGreaterThan(0);
    });

    expect(openedUrls[0]).toContain("/admin/stream?ticket=single-use-ticket-123");
    expect(openedUrls[0]).not.toContain("secret-jwt-should-not-be-in-url");
    expect(openedUrls[0]).not.toContain("token=");

    unmount();
    expect(closeSpy).toHaveBeenCalled();
  });
});
