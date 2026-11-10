export interface AuthenticatedUser {
  id: string;
  email: string;
  role: string;
}

export interface JwtAccessPayload {
  sub: string;
  email: string;
  role: string;
}

export interface SafeUserProfile {
  id: string;
  email: string;
  fullName: string | null;
  role: string;
  isActive: boolean;
  avatarUrl?: string | null;
  preferences?: any;
  storagePlan: string;
  subscriptionStatus: string;
  subscriptionExpiresAt: Date | null;
  storageQuotaBytes: number;
  storageUsedBytes: number;
  hasCloudAccess: boolean;
  createdAt: Date;
  updatedAt?: Date;
}

export interface AuthTokensResponse {
  accessToken: string;
  refreshToken: string;
}

export interface LoginResponse extends AuthTokensResponse {
  message: string;
  user: {
    id: string;
    email: string;
    fullName: string | null;
    role: string;
    storagePlan: string;
    subscriptionStatus: string;
    hasCloudAccess: boolean;
  };
}

export interface RegisterResponse {
  message: string;
  accessToken?: string;
  refreshToken?: string;
  user: {
    id: string;
    email: string;
    fullName: string | null;
    role: string;
    storagePlan: string;
    subscriptionStatus: string;
    hasCloudAccess: boolean;
    createdAt: Date;
  };
}

declare global {
  namespace Express {
    interface Request {
      user?: AuthenticatedUser;
    }
  }
}
