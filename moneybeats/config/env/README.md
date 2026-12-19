# Build configuration

Copy an example to a real file (the real files are ignored by Git) and fill
in the **publishable** key only:

```bash
cp config/env/development.example.json config/env/development.json
flutter run --dart-define-from-file=config/env/development.json
```

- `development`: your local Supabase stack (`supabase start`).
- `staging`: a separate Supabase project for testing builds.
- `production`: the live project. Only release builds use it.

Never put a secret key, service-role key or database password here. The app
refuses to use one (see `lib/core/config/cloud_config.dart`). Without these
values the app runs exactly as before: offline, with no account features.
