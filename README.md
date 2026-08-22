# AI PDF Reader

Flutter library app for **Windows** and **iOS**: import PDFs, read them page by page, highlight text, and ask an assistant that uses the whole document (RAG).

## What you need

1. Flutter 3.47+ on PATH (this repo was created with Flutter stable).
2. A [Supabase](https://supabase.com) project.
3. An [OpenAI](https://platform.openai.com) API key.
4. Visual Studio with the **Desktop development with C++** workload to run on Windows.
5. A Mac (or Codemagic / GitHub Actions macOS) to build the iOS app. You cannot produce an IPA from Windows.

## Supabase setup

1. In the SQL editor, run [`supabase/migrations/001_init.sql`](supabase/migrations/001_init.sql).
2. Authentication → enable **Email**, **Google**, and **Apple**.
3. For Google/Apple, set the redirect URL to:

   `com.aipdf.reader://login-callback/`

   Also add the Supabase callback URL from **Authentication → URL Configuration**.
4. Deploy functions (with [Supabase CLI](https://supabase.com/docs/guides/cli)):

```bash
supabase functions deploy ingest
supabase functions deploy ask
supabase secrets set OPENAI_API_KEY=sk-...
```

5. Copy the project URL and **anon** key.

## Run on Windows

```bash
flutter pub get
flutter run -d windows --dart-define=SUPABASE_URL=https://YOUR_PROJECT.supabase.co --dart-define=SUPABASE_ANON_KEY=YOUR_ANON_KEY
```

If you omit dart-define, the app shows a setup screen where you can paste the URL and anon key (stored locally).

## iOS

Open `ios/Runner.xcworkspace` on a Mac after `flutter pub get`. Add the URL scheme `com.aipdf.reader` (already in `Info.plist`). Enable Sign in with Apple on the App ID.

Cloud CI sketch (Codemagic / GitHub Actions): macOS runner, `flutter build ipa`, signing certs from Apple Developer.

## Using the reader

- **Add PDF** uploads the file, extracts text, and embeds chunks for search.
- Select a word, sentence, or paragraph, then **Highlight**, **Define**, **Meaning**, or **Ask**.
- Scanned PDFs with no text cannot be highlighted or sent to the assistant in v1.

## Limits (v1)

- 50 MB per PDF, 500 pages.
- `gpt-4o-mini` plus `text-embedding-3-small`.
- One conversation per document.
