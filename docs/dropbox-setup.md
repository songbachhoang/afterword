# Setting up the Dropbox inbox

Kobo's own Dropbox and Google Drive features are switched on only for some models, and not
the Libra 2. Afterword's reading planner brings a Dropbox inbox to any device running KOReader:
put a book in a Dropbox folder from your phone or computer, and it appears on the planner's
Next shelf.

## 1. Create a Dropbox app (once, about 3 minutes)

Afterword signs in with Dropbox's PKCE method, so it needs an app key but no secret.

1. Go to <https://www.dropbox.com/developers/apps> and sign in → **Create app**.
2. Choose **Scoped access**, then **App folder** (Afterword can then see only its own folder).
3. Name it, for example `Afterword for KOReader`. Names are unique across Dropbox; the folder appears
   as **Dropbox → Apps → <your app's name>**.
4. On the **Permissions** tab, tick `files.metadata.read` and `files.content.read`, then **Submit**.
   Afterword never writes to Dropbox.
5. On the **Settings** tab, set **Allow public clients (Implicit Grant & PKCE)** to **Allow**.
6. Copy the **App key** from the Settings tab.

## 2. Link the Kobo (once)

Easiest, from your phone: **Afterword → Reading planner → menu → Link Dropbox from your phone**.
Scan the code; on the page that opens, paste the app key, sign in to Dropbox, tap **Allow**, and
paste the code Dropbox shows. Or on the Kobo itself:

1. On the Kobo: **Afterword → Reading planner → menu → Link Dropbox**, and type the app key.
2. Scan the QR code with your phone, sign in to Dropbox, tap **Allow**.
3. Dropbox shows a code. Tap the QR screen on the Kobo and type the code.

The Kobo keeps only a refresh token, which can read just that app folder. To cut it off,
use **Unlink Dropbox** in the planner, or remove the app under Dropbox's settings →
Connected apps.

## 3. Use it

- Put EPUBs, PDFs and other book files in **Dropbox → Apps → <your app's name>**.
- On the Kobo, tap **sync** in the planner. Afterword also checks by itself when Wi-Fi
  connects, at most every 30 minutes.
- New books download to a `Afterword inbox` folder on the Kobo and land on the **Next** shelf.
  Books already downloaded are never fetched twice; removing a file from Dropbox doesn't
  remove it from the Kobo.

Since `Afterword inbox` is a visible folder, Kobo's own reader lists those books too.
