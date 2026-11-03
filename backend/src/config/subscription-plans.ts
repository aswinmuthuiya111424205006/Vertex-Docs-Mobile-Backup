export interface SubscriptionPlanConfig {
  id: string;
  name: string;
  description: string;
  price: number; // in INR rupees
  pricePaise: number; // in paise for payment gateways (₹1 = 100 paise)
  currency: string;
  billingCycle: "FOREVER" | "MONTHLY" | "YEARLY";
  durationDays: number;
  storageQuotaBytes: number; // 5 GB = 5 * 1024 * 1024 * 1024 = 5368709120
  storageQuotaLabel: string;
  popular?: boolean;
  savingsBadge?: string;
  features: string[];
}

export const SUBSCRIPTION_PLANS: Record<string, SubscriptionPlanConfig> = {
  FREE: {
    id: "FREE",
    name: "Free",
    description: "Essential local device storage and document tools",
    price: 0,
    pricePaise: 0,
    currency: "INR",
    billingCycle: "FOREVER",
    durationDays: 0,
    storageQuotaBytes: 0,
    storageQuotaLabel: "Local Only",
    features: [
      "Local Vault Storage only",
      "Documents stored securely on phone",
      "Create and edit Word documents",
      "Local PDF and document management",
      "No Cloud Vault access",
      "No cloud backup or synchronization",
    ],
  },
  PRO_MONTHLY: {
    id: "PRO_MONTHLY",
    name: "Pro Monthly",
    description: "Full cloud vault sync and multi-device access",
    price: 49,
    pricePaise: 4900,
    currency: "INR",
    billingCycle: "MONTHLY",
    durationDays: 30,
    storageQuotaBytes: 5 * 1024 * 1024 * 1024, // 5,368,709,120 bytes (5 GB)
    storageQuotaLabel: "5 GB Cloud Vault",
    popular: false,
    features: [
      "5 GB Cloud Vault Storage",
      "Cloud document upload and download",
      "Cloud backup and synchronization",
      "Access documents across multiple devices",
      "Local + Cloud dual storage",
      "Priority customer support",
    ],
  },
  PRO_YEARLY: {
    id: "PRO_YEARLY",
    name: "Pro Yearly",
    description: "Maximum savings with 12 months of cloud vault access",
    price: 499,
    pricePaise: 49900,
    currency: "INR",
    billingCycle: "YEARLY",
    durationDays: 365,
    storageQuotaBytes: 5 * 1024 * 1024 * 1024, // 5,368,709,120 bytes (5 GB)
    storageQuotaLabel: "5 GB Cloud Vault",
    popular: true,
    savingsBadge: "Save 15%",
    features: [
      "5 GB Cloud Vault Storage",
      "All Pro features included",
      "Annual billing (Best value)",
      "Cloud backup and synchronization",
      "Access documents across multiple devices",
      "Local + Cloud dual storage",
      "Priority customer support",
    ],
  },
};
