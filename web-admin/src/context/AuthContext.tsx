import React, { createContext, useContext, useEffect, useRef, useState } from "react";
import {
  apiRequest,
  clearStoredTokens,
  getStoredTokens,
  setStoredTokens,
} from "../api/client";

export interface AuthUser {
  id: string;
  email: string;
  fullName: string | null;
  role: string;
  adminPermissions?: string[];
  storagePlan?: string;
  subscriptionStatus?: string;
}

interface AuthContextValue {
  user: AuthUser | null;
  loading: boolean;
  isAdmin: boolean;
  hasPermission: (perm: string) => boolean;
  login: (email: string, password: string) => Promise<void>;
  logout: () => Promise<void>;
  refreshUser: () => Promise<void>;
}

const AuthContext = createContext<AuthContextValue>({
  user: null,
  loading: true,
  isAdmin: false,
  hasPermission: () => false,
  login: async () => {},
  logout: async () => {},
  refreshUser: async () => {},
});

const ADMIN_ROLES = new Set([
  "SUPER_ADMIN",
  "MAIN_ADMIN",
  "OPERATIONS_ADMIN",
  "TEAM_ADMIN",
  "ADMIN",
  "FINANCE_ADMIN",
  "SUPPORT_ADMIN",
]);

export const AuthProvider: React.FC<{ children: React.ReactNode }> = ({ children }) => {
  const [user, setUser] = useState<AuthUser | null>(null);
  const [loading, setLoading] = useState(true);
  const heartbeatTimerRef = useRef<ReturnType<typeof setInterval> | null>(null);
  const skipImmediateHeartbeatRef = useRef(false);

  const stopHeartbeat = () => {
    if (heartbeatTimerRef.current !== null) {
      clearInterval(heartbeatTimerRef.current);
      heartbeatTimerRef.current = null;
    }
  };

  useEffect(() => {
    if (!user?.id) {
      stopHeartbeat();
      return;
    }

    const sendHeartbeat = () => {
      void apiRequest("/auth/heartbeat", { method: "POST" }).catch(() => {});
    };

    stopHeartbeat();
    if (skipImmediateHeartbeatRef.current) {
      skipImmediateHeartbeatRef.current = false;
    } else {
      sendHeartbeat();
    }
    heartbeatTimerRef.current = setInterval(sendHeartbeat, 45_000);

    return () => {
      stopHeartbeat();
    };
  }, [user?.id]);

  const refreshUser = async () => {
    const { accessToken } = getStoredTokens();
    if (!accessToken) {
      setUser(null);
      setLoading(false);
      return;
    }
    try {
      const res = await apiRequest<{ user: AuthUser }>("/auth/me");
      setUser(res.user);
    } catch {
      clearStoredTokens();
      setUser(null);
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    void refreshUser();
  }, []);

  const login = async (email: string, password: string) => {
    const res = await apiRequest<{
      accessToken: string;
      refreshToken: string;
      user: AuthUser;
    }>("/auth/login", {
      method: "POST",
      body: JSON.stringify({
        email: email.trim(),
        password,
        deviceInfo: "JM Vertex Docs Web",
      }),
    });
    setStoredTokens(res.accessToken, res.refreshToken);
    skipImmediateHeartbeatRef.current = true;
    setUser(res.user);
  };

  const logout = async () => {
    stopHeartbeat();
    const { refreshToken } = getStoredTokens();
    try {
      if (refreshToken) {
        await apiRequest("/auth/logout", {
          method: "POST",
          body: JSON.stringify({ refreshToken }),
        });
      }
    } catch {
      // Ignore logout network failures
    } finally {
      clearStoredTokens();
      setUser(null);
    }
  };

  const isAdmin = Boolean(user && ADMIN_ROLES.has((user.role || "").toUpperCase()));
  const hasPermission = (perm: string) => {
    if (!user || !isAdmin) return false;
    return Array.isArray(user.adminPermissions) && user.adminPermissions.includes(perm);
  };

  return (
    <AuthContext.Provider
      value={{ user, loading, isAdmin, hasPermission, login, logout, refreshUser }}
    >
      {children}
    </AuthContext.Provider>
  );
};

export function useAuth() {
  return useContext(AuthContext);
}
