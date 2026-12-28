# Ledger browser demo

Runs the real app from `../lib` in a browser, with sample data. GitHub Actions
(`.github/workflows/pages.yml`) builds this package automatically and deploys it
to `/app` alongside `docs/index.html` on GitHub Pages — compiled web artifacts
are not committed to git.

Everything that needs Android has a stand-in, in `lib/browser_stand_ins.dart` and
`no_google_sign_in/`:

- Data is kept in memory, so reloading the page starts over.
- PDF statements are downloaded instead of shared.
- Google Drive sync is off, and the update check always reports the latest version.

## Local preview

```bash
cd web_demo
flutter pub get
flutter build web --release --pwa-strategy=none --no-wasm-dry-run
```

Then serve `docs/` with `web_demo/build/web` copied into a temporary `app/` folder
(do not commit built output under `docs/app/`).
