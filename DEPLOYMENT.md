# WBBus Go - Platform Deployment & Operations Guide

This guide outlines deployment procedures for **WBBus Go** across Web (Firebase Hosting), Android, and iOS.

---

## 1. Prerequisites & Environment Setup

Ensure you have installed:
- Flutter SDK `>=3.3.0`
- Firebase CLI (`npm install -g firebase-tools`)
- Android SDK & Xcode (for iOS builds)

---

## 2. Firebase Deployment & Hosting

### Deploying Web App & Firebase Hosting
1. Build the production Web bundle:
   ```bash
   flutter build web --release
   ```
2. Initialize and deploy to Firebase Hosting:
   ```bash
   firebase login
   firebase deploy --only hosting
   ```

### Deploying Firestore Security Rules
1. Apply production Firestore rules:
   ```bash
   firebase deploy --only firestore:rules
   ```

---

## 3. Mobile Platform Builds

### Building Android APK & App Bundle
```bash
flutter build apk --release
flutter build appbundle --release
```

### Building iOS Release
```bash
flutter build ios --release
```

---

## 4. Support & Maintenance Contact

For technical queries, operational updates, and production support:
- **Email**: `techveda68@gmail.com`
- **Application Label**: `WBSG`
- **Official Organization**: `WBBus Go`
