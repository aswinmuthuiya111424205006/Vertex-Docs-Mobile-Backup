# Windows IPv4 Preference Remediation — Final Verification Report

**Auditor / Specialist:** Senior Windows Network Engineer & Antigravity Troubleshooting Specialist  
**Date:** November 7, 2026  
**Target:** Google Cloud Code API / Antigravity Streaming Stability (`daily-cloudcode-pa.googleapis.com`)  
**Remediation Method:** Windows RFC 6724 Prefix Policy Precedence Adjustment (Option 1)  
**Remediation Status:** **APPLIED — PENDING ANTIGRAVITY STREAMING VALIDATION**  
**Network & Application Health:** **VERIFIED PASS (DNS, TCP 443, HTTPS, Node.js Backend)**

---

## 1. Initial Configuration & Context

Antigravity experienced repeated connection aborts with error `wsasend: An existing connection was forcibly closed by the remote host` (Winsock error 10054 / `WSAECONNRESET`, Error ID: `59de6249-faa9-4a8c-9817-f0070df3b6d1`) while streaming Server-Sent Events (SSE) from `daily-cloudcode-pa.googleapis.com`.

The host operates on Android USB Tethering (`Ethernet 3` Remote NDIS) over the Reliance Jio cellular network. Windows default address selection (RFC 6724) prioritized IPv6 over IPv4, exposing long-lived SSE connections to cellular carrier middlebox RSTs and path MTU clamping (1368 bytes actual vs 1500 bytes configured).

### Initial Prefix Policy Baseline:
```
Precedence  Label  Prefix
----------  -----  --------------------------------
        50      0  ::1/128
        40      1  ::/0            <-- Default IPv6 (Preferred)
        35      4  ::ffff:0:0/96   <-- IPv4-mapped (Subordinate)
        30      2  2002::/16
         5      5  2001::/32
         3     13  fc00::/7
         1     11  fec0::/10
         1     12  3ffe::/16
         1      3  ::/96
```

---

## 2. Permission & Token Elevation Diagnosis (Phase 1)

A security token inspection was executed to diagnose why direct non-interactive script execution failed:

| Check | Value / Output | Security Assessment |
|---|---|---|
| **Current User** | `baby\aswin` | Primary interactive user account |
| **Microsoft Account** | `aswinmuthaiya43@gmail.com` | Cloud identity provider (`AuthenticationType: CloudAP`) |
| **Token Elevation** | `IsElevated: False` | Process running in non-elevated context |
| **Integrity Level** | `Mandatory Label\Medium Mandatory Level` (S-1-16-8192) | Standard user rights token |
| **Administrators Group** | `BUILTIN\Administrators` | **`Group used for deny only`** (S-1-5-32-544) |
| **Admin Local Account** | `NT AUTHORITY\Local account and member of Administrators group` | **`Group used for deny only`** (S-1-5-114) |

### Technical Analysis:
Under Windows User Account Control (UAC) token splitting, interactive processes spawned by IDEs run with a filtered Medium Integrity token where `BUILTIN\Administrators` is designated as a Deny-Only SID. Because global TCP/IP kernel stack modifications require an elevated token (`High Mandatory Level` / `Run as administrator`), non-interactive agent execution was blocked by design.

---

## 3. Verified Command Execution & Policy State (Phase 2 & 3)

### 3.1 Elevated Manual Execution
The user launched an elevated Administrator PowerShell session and executed the approved remediation command:
```powershell
netsh interface ipv6 set prefixpolicy ::ffff:0:0/96 45 4
```

### 3.2 System Return Code
```
Ok.
```

### 3.3 Active Verified Prefix Policy Table (`netsh interface ipv6 show prefixpolicies`)
```
Precedence  Label  Prefix
----------  -----  --------------------------------
        50      0  ::1/128
        45      4  ::ffff:0:0/96   <-- IPv4-mapped (NOW PREFERRED OVER IPv6)
        40      1  ::/0            <-- Default IPv6 (Subordinate to IPv4)
        30      2  2002::/16
         5      5  2001::/32
         3     13  fc00::/7
         1     11  fec0::/10
         1     12  3ffe::/16
         1      3  ::/96
```

### 3.4 Windows Resolver Address Sorting Verification
Windows Winsock name resolution was tested via `[System.Net.Dns]::GetHostAddresses("daily-cloudcode-pa.googleapis.com")`:
```
IPAddressToString AddressFamily
----------------- -------------
172.217.116.4      InterNetwork  (IPv4 - First Preference)
172.217.117.4      InterNetwork  (IPv4 - Second Preference)
172.217.115.4      InterNetwork  (IPv4)
172.217.118.4      InterNetwork  (IPv4)
172.217.119.4      InterNetwork  (IPv4)
172.217.113.4      InterNetwork  (IPv4)
```
**Result:** Verified. Dual-stack DNS queries now return IPv4 addresses first, ensuring Antigravity connects over the more resilient IPv4 route.

---

## 4. Connectivity & Service Health Verification (Phase 4)

Connectivity across the network stack and local microservices remains fully functional:

| Target / Check | Protocol | Endpoint | Result | Telemetry & Details |
|---|---|---|---|---|
| **DNS Resolution** | Dual-Stack | `daily-cloudcode-pa.googleapis.com` | **PASS** | Resolves dual-stack A and AAAA in <30ms |
| **TCP Port 443** | IPv4 | `172.217.117.4:443` | **PASS** | `TcpTestSucceeded: True` via `10.247.211.55` |
| **TCP Port 443** | IPv6 | `[2001:4860:4844:400::]:443` | **PASS** | `TcpTestSucceeded: True` via `2409:40f4:...` |
| **HTTPS POST Probe** | IPv4 | `daily-cloudcode-pa.googleapis.com` | **PASS** | HTTP 401 in 0.207s (Expected ESF auth challenge) |
| **HTTPS POST Probe** | IPv6 | `daily-cloudcode-pa.googleapis.com` | **PASS** | HTTP 401 in 0.196s (Expected ESF auth challenge) |
| **Backend API Health** | HTTP | `http://localhost:5000/api/health` | **PASS** | `status: healthy`, `database: connected`, uptime >3,900s |
| **Gateway Auth & Isolation** | Integration | `backend/src/tests/gateway-auth-isolation.test.ts` | **PASS** | 8/8 scenarios passed (100% tenant isolation) |

---

## 5. Streaming Stability & Validation Status

- **Remediation Status:** **APPLIED — PENDING ANTIGRAVITY STREAMING VALIDATION**
- **Validation Criteria:** While the TCP/IP kernel stack is now configured to prefer IPv4 and turn-based model interactions are succeeding, **the Google Cloud Code SSE streaming issue is not claimed to be permanently fixed** until multiple subsequent real-time streaming operations and long-running agent interactions complete without error.
- **Monitoring Strategy:** Antigravity streaming telemetry will be continuously observed across subsequent Milestone tasks to confirm zero occurrences of Winsock error 10054.

---

## 6. Rollback Instructions (Phase 5)

If connectivity degrades or you wish to restore Windows factory defaults at any time, run in an elevated Administrator PowerShell prompt:

```powershell
# Restore exact original precedence
netsh interface ipv6 set prefixpolicy ::ffff:0:0/96 35 4

# Or reset all IPv6 prefix policies to factory defaults
netsh interface ipv6 reset
```

---

## 7. Safety & Compliance Confirmation

- **IPv6 Stack:** Fully active and intact (not disabled globally).
- **Firewall & Defender:** Completely untouched and active.
- **Application Code & Secrets:** Zero code modified; zero `.env` secrets or tokens exposed.
- **Git Status:** Clean; no commits, pushes, or deployments.
