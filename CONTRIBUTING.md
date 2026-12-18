# Contributing to JM Vertex Docs Mobile

Thank you for contributing to **JM Vertex Docs Mobile**.

## Development Workflow

1. Create a feature or fix branch from `main` or `develop`:
   ```bash
   git checkout -b feature/your-feature-name
   ```
2. Keep changes scoped to the relevant module (`mobile/`, `backend/`, `web-admin/`, or `ai-service/`).
3. Never commit `.env` files, API keys, keystores (`*.jks`, `*.keystore`), `key.properties`, database dumps (`*.dump`, `*.db`), or build artifacts (`build/`, `dist/`).
4. Update `.env.example` whenever adding or modifying environment variables.

## Running Checks Before Opening a Pull Request

### Flutter (`mobile/`)
```bash
cd mobile
flutter pub get
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
```

### Backend (`backend/`)
```bash
cd backend
npm install
npx tsc --noEmit
npm run build
npm test
```

### Web Admin (`web-admin/`)
```bash
cd web-admin
npm install
npm run build
npm test
```

## Pull Request Guidelines

- Provide a clear summary of the problem, root cause, and solution.
- Reference any related issues or audit reports.
- Include actual test and analyzer output for the modules you touched.
