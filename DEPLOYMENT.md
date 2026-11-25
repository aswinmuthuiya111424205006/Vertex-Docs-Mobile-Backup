# JM Vertex Docs Mobile — Production Deployment Guide

This guide details the deployment of the JM Vertex Docs platform across Render, PostgreSQL (Neon/Managed), AWS S3, and Android Play Store release builds.

---

## 1. Production Architecture Overview

- **REST API Gateway**: Hosted on [Render](https://render.com) Web Services.
  - Live Service: `https://vertex-docs-mobile-app-development.onrender.com/api`
  - Connected Repository: `https://github.com/Aswin9342373834/Vertex-Docs-Mobile-App-Development`
  - Root Directory: `backend`
  - Environment: Node.js 20+
- **Database**: PostgreSQL 18 (Neon Serverless / Render Managed PostgreSQL).
- **Binary Storage**: AWS S3 Bucket in Mumbai (`ap-south-1`).
- **Mobile Client**: Flutter Android APK & App Bundle (AAB).

---

## 2. Render Deployment Configuration

### Service Settings
- **Name**: `vertex-docs-mobile-app-development`
- **Region**: Singapore or Frankfurt (choose nearest to database)
- **Branch**: `main`
- **Root Directory**: `backend`
- **Build Command**:
  ```bash
  npm install && npx prisma generate && npm run build
  ```
- **Start Command**:
  ```bash
  npm run start
  ```

### Production Environment Variables (Configured in Render Dashboard)
| Variable | Value / Description | Sensitive |
| :--- | :--- | :--- |
| `NODE_ENV` | `production` | No |
| `PORT` | `10000` (or dynamic `$PORT`) | No |
| `DATABASE_URL` | `postgresql://user:pass@ep-sample.ap-south-1.aws.neon.tech/vertex_docs_db?sslmode=require` | Yes |
| `JWT_SECRET` | 64-character high-entropy secret string | Yes |
| `JWT_EXPIRES_IN` | `15m` | No |
| `JWT_REFRESH_SECRET` | 64-character high-entropy secret string | Yes |
| `JWT_REFRESH_EXPIRES_IN` | `7d` | No |
| `STORAGE_PROVIDER` | `s3` | No |
| `AWS_REGION` | `ap-south-1` | No |
| `AWS_S3_BUCKET` | `vertex-docs-storage-mumbai` | No |
| `AWS_ACCESS_KEY_ID` | Production IAM Access Key | Yes |
| `AWS_SECRET_ACCESS_KEY` | Production IAM Secret Access Key | Yes |
| `RAZORPAY_KEY_ID` | Production/Test Razorpay Key ID | Yes |
| `RAZORPAY_KEY_SECRET` | Production/Test Razorpay Key Secret | Yes |
| `CORS_ORIGIN` | `*` or mobile package origin | No |

### Verifying Render Deployment
Once deployed, execute:
```bash
curl -i https://vertex-docs-mobile-app-development.onrender.com/api/health
```
Expected output:
```json
{
  "status": "healthy",
  "service": "vertex-docs-backend",
  "database": "connected"
}
```

---

## 3. AWS S3 Bucket Setup (Mumbai `ap-south-1`)

1. **Create Bucket**:
   - Bucket Name: `vertex-docs-storage-mumbai`
   - Region: `ap-south-1` (Asia Pacific - Mumbai)
2. **Block Public Access**:
   - Enable "Block *all* public access".
3. **Bucket Policy / IAM Policy**:
   Grant the backend IAM user the least-privilege permissions required:
   ```json
   {
     "Version": "2012-10-17",
     "Statement": [
       {
         "Sid": "VertexDocsStorageAccess",
         "Effect": "Allow",
         "Action": [
           "s3:PutObject",
           "s3:GetObject",
           "s3:DeleteObject",
           "s3:ListBucket"
         ],
         "Resource": [
           "arn:aws:s3:::vertex-docs-storage-mumbai",
           "arn:aws:s3:::vertex-docs-storage-mumbai/*"
         ]
       }
     ]
   }
   ```
4. **CORS Configuration**:
   ```json
   [
     {
       "AllowedHeaders": ["*"],
       "AllowedMethods": ["GET", "PUT", "POST", "HEAD"],
       "AllowedOrigins": ["*"],
       "ExposeHeaders": ["ETag"]
     }
   ]
   ```

---

## 4. Flutter Android Release Build

### 1. Keystore Configuration
Ensure `android/key.properties` is configured securely on the build machine (never committed to git):
```properties
storePassword=YOUR_STORE_PASSWORD
keyPassword=YOUR_KEY_PASSWORD
keyAlias=vertexdocs
storeFile=/path/to/keystore/upload-keystore.jks
```

### 2. Gradle Toolchain Check
Verify `mobile/android/gradle.properties` contains:
```properties
org.gradle.java.installations.auto-detect=false
org.gradle.java.home=C:/Program Files/Android/Android Studio/jbr
```

### 3. Generate Android App Bundle (AAB) for Play Store:
```bash
cd mobile
flutter pub get
flutter build appbundle --release
```
Output: `build/app/outputs/bundle/release/app-release.aab`

### 4. Generate Universal Release APK:
```bash
flutter build apk --release
```
Output: `build/app/outputs/flutter-apk/app-release.apk`
