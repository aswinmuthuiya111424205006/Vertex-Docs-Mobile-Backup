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

  it("delays first post-login heartbeat until 45s interval, continues periodically, and stops cleanly on logout and unmount", async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true });
    let heartbeatCount = 0;

    try {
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
                  accessToken: "jwt-hb",
                  refreshToken: "ref-hb",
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
          if (u.includes("/auth/heartbeat") && init?.method === "POST") {
            heartbeatCount += 1;
            return {
              ok: true,
              status: 200,
              text: async () => JSON.stringify({ online: true, serverTime: new Date().toISOString() }),
            };
          }
          if (u.includes("/auth/logout")) {
            return {
              ok: true,
              status: 200,
              text: async () => JSON.stringify({ message: "Logged out" }),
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
        expect(screen.getByText("Logout")).toBeInTheDocument();
      });
      // Backend login already records initial presence; no immediate duplicate heartbeat at t=0
      expect(heartbeatCount).toBe(0);

      await vi.advanceTimersByTimeAsync(45_000);
      expect(heartbeatCount).toBe(1);

      await vi.advanceTimersByTimeAsync(45_000);
      expect(heartbeatCount).toBe(2);

      // Logout stops the heartbeat timer immediately
      fireEvent.click(screen.getByRole("button", { name: /logout/i }));
      await waitFor(() => {
        expect(screen.getByText("Welcome to Vertex Docs")).toBeInTheDocument();
      });
      const countAtLogout = heartbeatCount;
      await vi.advanceTimersByTimeAsync(90_000);
      expect(heartbeatCount).toBe(countAtLogout);

      // Log back in: again no immediate t=0 heartbeat; unmount clears timer
      fireEvent.change(screen.getByPlaceholderText("name@example.com"), {
        target: { value: "super@example.com" },
      });
      fireEvent.change(screen.getByPlaceholderText("Enter your password"), {
        target: { value: "Password123!" },
      });
      fireEvent.click(screen.getByRole("button", { name: /sign in/i }));
      await waitFor(() => {
        expect(screen.getByText("Logout")).toBeInTheDocument();
      });
      expect(heartbeatCount).toBe(countAtLogout);

      await vi.advanceTimersByTimeAsync(45_000);
      expect(heartbeatCount).toBe(countAtLogout + 1);

      const countBeforeUnmount = heartbeatCount;
      unmount();
      await vi.advanceTimersByTimeAsync(90_000);
      expect(heartbeatCount).toBe(countBeforeUnmount);
    } finally {
      vi.useRealTimers();
    }
  });

  it("AuditLogsPage fetches /admin/audit-logs and switches to GET /admin/login-history", async () => {
    const requestedUrls: string[] = [];

    vi.stubGlobal(
      "fetch",
      vi.fn(async (url: string) => {
        const u = String(url);
        requestedUrls.push(u);
        if (u.includes("/auth/login")) {
          return {
            ok: true,
            status: 200,
            text: async () =>
              JSON.stringify({
                accessToken: "jwt-logs",
                refreshToken: "ref-logs",
                user: {
                  id: "sa1",
                  email: "super@example.com",
                  fullName: "Super Admin",
                  role: "SUPER_ADMIN",
                  adminPermissions: ["DASHBOARD_VIEW", "AUDIT_LOGS_VIEW"],
                },
              }),
          };
        }
        if (u.includes("/admin/audit-logs")) {
          return {
            ok: true,
            status: 200,
            text: async () =>
              JSON.stringify({
                data: {
                  items: [
                    {
                      id: "a1",
                      actorEmail: "super@example.com",
                      actorRole: "SUPER_ADMIN",
                      action: "USER_STATUS_UPDATED",
                      result: "SUCCESS",
                      createdAt: "2026-12-08T10:00:00Z",
                    },
                  ],
                },
              }),
          };
        }
        if (u.includes("/admin/login-history")) {
          return {
            ok: true,
            status: 200,
            text: async () =>
              JSON.stringify({
                data: {
                  items: [
                    {
                      id: "lh1",
                      email: "loginuser@example.com",
                      role: "USER",
                      success: true,
                      failureReason: null,
                      ipAddress: "127.0.0.1",
                      createdAt: "2026-12-08T10:05:00Z",
                    },
                    {
                      id: "lh2",
                      email: "logoutuser@example.com",
                      role: "USER",
                      success: true,
                      failureReason: "LOGOUT",
                      ipAddress: "127.0.0.1",
                      createdAt: "2026-12-08T10:06:00Z",
                    },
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
                kpis: { totalUsers: 5 },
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
      expect(screen.getByText("Audit Logs")).toBeInTheDocument();
    });

    fireEvent.click(screen.getByText("Audit Logs"));
    await waitFor(() => {
      expect(screen.getByText("USER_STATUS_UPDATED")).toBeInTheDocument();
    });

    fireEvent.click(screen.getByRole("button", { name: "Login History" }));
    await waitFor(() => {
      expect(screen.getByText("loginuser@example.com")).toBeInTheDocument();
    });

    expect(requestedUrls.some((u) => u.includes("/admin/login-history"))).toBe(true);
    expect(screen.getByText("logoutuser@example.com")).toBeInTheDocument();
    expect(screen.getByText("LOGIN")).toBeInTheDocument();
    expect(screen.getByText("LOGOUT")).toBeInTheDocument();
    expect(screen.queryByText("USER_STATUS_UPDATED")).not.toBeInTheDocument();
  });

  it("handles non-JSON 502 gateway errors cleanly during sign in", async () => {
    vi.stubGlobal(
      "fetch",
      vi.fn(async () => ({
        ok: false,
        status: 502,
        statusText: "Bad Gateway",
        text: async () => "<html><body>502 Bad Gateway</body></html>",
      }))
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
      expect(screen.getByText("Backend Service Unavailable")).toBeInTheDocument();
    });
  });

  it("displays accurate ONLINE status on UsersPage for >50 users beyond page 1 using batched userIds", async () => {
    const requestedUrls: string[] = [];

    vi.stubGlobal(
      "fetch",
      vi.fn(async (url: string) => {
        const u = String(url);
        requestedUrls.push(u);

        if (u.includes("/auth/login")) {
          return {
            ok: true,
            status: 200,
            text: async () =>
              JSON.stringify({
                accessToken: "jwt-users-pag",
                refreshToken: "ref-users-pag",
                user: {
                  id: "sa1",
                  email: "super@example.com",
                  fullName: "Super Admin",
                  role: "SUPER_ADMIN",
                  adminPermissions: ["DASHBOARD_VIEW", "USERS_VIEW"],
                },
              }),
          };
        }
        if (u.includes("/admin/users?")) {
          const isPage2 = u.includes("page=2");
          return {
            ok: true,
            status: 200,
            text: async () =>
              JSON.stringify({
                data: {
                  items: isPage2
                    ? [
                        {
                          id: "u55",
                          email: "user55@example.com",
                          fullName: "User FiftyFive",
                          role: "USER",
                          storagePlan: "FREE",
                          subscriptionStatus: "FREE",
                          storageUsedBytes: 100,
                          isActive: true,
                        },
                        {
                          id: "u56",
                          email: "user56@example.com",
                          fullName: "User FiftySix",
                          role: "USER",
                          storagePlan: "FREE",
                          subscriptionStatus: "FREE",
                          storageUsedBytes: 100,
                          isActive: true,
                        },
                      ]
                    : [
                        {
                          id: "u1",
                          email: "user1@example.com",
                          fullName: "User One",
                          role: "USER",
                          storagePlan: "FREE",
                          subscriptionStatus: "FREE",
                          storageUsedBytes: 100,
                          isActive: true,
                        },
                      ],
                  pagination: { page: isPage2 ? 2 : 1, totalPages: 4, total: 60 },
                },
              }),
          };
        }
        if (u.includes("/admin/presence")) {
          // Simulate onlineUsers list capped at top 50 (so u55 is NOT in onlineUsers)
          // while statusesByUserId accurately reflects u55 = ONLINE and u56 = OFFLINE.
          const isPage2Presence = u.includes("u55");
          return {
            ok: true,
            status: 200,
            text: async () =>
              JSON.stringify({
                data: {
                  onlineCount: 51,
                  offlineCount: 9,
                  activeSessionsCount: 51,
                  statusesByUserId: isPage2Presence
                    ? { u55: "ONLINE", u56: "OFFLINE" }
                    : { u1: "OFFLINE" },
                  onlineUsers: [{ id: "u2", email: "user2@example.com" }],
                  offlineUsers: [{ id: "u1", email: "user1@example.com" }],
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
                kpis: { totalUsers: 60 },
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
      expect(screen.getByText("Users")).toBeInTheDocument();
    });

    fireEvent.click(screen.getByText("Users"));
    await waitFor(() => {
      expect(screen.getByText("User One")).toBeInTheDocument();
    });

    // Navigate to Page 2 (users > 50)
    fireEvent.click(screen.getByRole("button", { name: "Next" }));
    await waitFor(() => {
      expect(screen.getByText("User FiftyFive")).toBeInTheDocument();
    });

    expect(requestedUrls.some((u) => u.includes("/admin/presence?userIds=u55%2Cu56"))).toBe(true);
    expect(screen.getByText("ONLINE")).toBeInTheDocument();
    expect(screen.getByText("OFFLINE")).toBeInTheDocument();
  });

  it("does not display OFFLINE when a displayed user has no entry in statusesByUserId", async () => {
    vi.stubGlobal(
      "fetch",
      vi.fn(async (url: string) => {
        const u = String(url);
        if (u.includes("/auth/login")) {
          return {
            ok: true,
            status: 200,
            text: async () =>
              JSON.stringify({
                accessToken: "jwt-missing-presence",
                refreshToken: "ref-missing-presence",
                user: {
                  id: "sa1",
                  email: "super@example.com",
                  fullName: "Super Admin",
                  role: "SUPER_ADMIN",
                  adminPermissions: ["DASHBOARD_VIEW", "USERS_VIEW", "SYSTEM_HEALTH_VIEW"],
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
                      id: "u-unknown",
                      fullName: "User Unknown Presence",
                      email: "unknown@example.com",
                      role: "USER",
                      storagePlan: "FREE",
                      storageUsedBytes: 100,
                      isActive: true,
                    },
                  ],
                  pagination: { page: 1, totalPages: 1, total: 1 },
                },
              }),
          };
        }
        if (u.includes("/admin/presence")) {
          return {
            ok: true,
            status: 200,
            text: async () =>
              JSON.stringify({
                data: {
                  onlineCount: 0,
                  offlineCount: 0,
                  activeSessionsCount: 0,
                  statusesByUserId: {},
                  onlineUsers: [],
                  offlineUsers: [],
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
                kpis: { totalUsers: 1 },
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
      expect(screen.getByText("Users")).toBeInTheDocument();
    });

    fireEvent.click(screen.getByText("Users"));
    await waitFor(() => {
      expect(screen.getByText("User Unknown Presence")).toBeInTheDocument();
    });

    expect(screen.getByText("ACTIVE")).toBeInTheDocument();
    expect(screen.queryByText("OFFLINE")).not.toBeInTheDocument();
    expect(screen.queryByText("ONLINE")).not.toBeInTheDocument();
  });
});
