# Vertex Docs Mobile — Monorepo

Secure, cross-platform document-management application combining a modern Flutter mobile client, a hardened Node.js/TypeScript REST API, and PostgreSQL 18.

---

## Repository Structure

```text
Vertex-Docs-Mobile-App-Development/
├── mobile/                  # Flutter application (Dart, Material UI, Android/iOS)
├── backend/                 # Node.js, Express, TypeScript, Prisma ORM, PostgreSQL
├── docs/                    # Architecture, setup guide, API spec, and security policies
│   ├── ARCHITECTURE.md
│   ├── SETUP_GUIDE.md
│   ├── API_SPECIFICATION.md
│   └── SECURITY.md
├── .gitignore               # Monorepo root ignore rules
└── README.md                # Project documentation
```

---

## Technology Stack

### Mobile Client (`mobile/`)
- **Framework**: Flutter 3.47+ / Dart
- **Platforms**: Android, iOS, Web, Windows
- **Features**: Document viewing, secure storage, authenticated API communication

### Backend Service (`backend/`)
- **Runtime**: Node.js (v24+) / TypeScript (v5+)
- **Framework**: Express.js
- **ORM**: Prisma ORM (v6.4.1)
- **Database**: PostgreSQL 18
- **Security**: Helmet, CORS, bcrypt password hashing, JWT access/refresh token rotation, Zod environment validation

---

## Quickstart

### 1. Database
Ensure PostgreSQL 18 is running and configure the `vertex_docs_db` database and `vertex_docs_app` role:
```bash
# Refer to docs/SETUP_GUIDE.md for detailed setup scripts
```

### 2. Backend
```bash
cd backend
npm install
cp .env.example .env
# Edit .env with your local database password
npm run verify-db
npm run build
npm run dev
```

### 3. Mobile
```bash
cd mobile
flutter pub get
flutter analyze
flutter run
```

---

## Documentation

- [System Architecture](docs/ARCHITECTURE.md)
- [Local Setup Guide](docs/SETUP_GUIDE.md)
- [REST API Specification](docs/API_SPECIFICATION.md)
- [Security Guidelines](docs/SECURITY.md)

---

## License

Proprietary — All rights reserved.
