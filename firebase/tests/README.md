# Firestore rules tests

Two-user checks for `firebase/firestore.rules`, run in the local Firestore emulator
(no real project is touched). Run them before every `firebase deploy --only firestore:rules`.

```
cd firebase/tests
npm install
npm test
```

Needs Java 11+ for the emulator. Every line should print PASS.
