# Neuer Kunde: eigenes Repository, eigener Server, eigenes Cloudflare

Jeder Kunde (Laden) bekommt **alles getrennt**: ein eigenes GitHub-Repository,
ein eigenes Cloudflare-Konto mit eigenem Server und eigener Datenbank, eigene
Stripe-, Google- und Apple-Konten. Der Code kommt aus diesem Produkt-Repository
und wird pro Kunde angepasst (Farben, Texte, Bilder, bei Bedarf eigene Screens).

Rechne pro Kunde mit 1 bis 2 Tagen Einrichtung, wenn alle Konten bereitstehen.
Die längste Wartezeit ist meist das Apple-Entwicklerkonto des Ladens (D-U-N-S).

## 0. Einmalig in diesem Repository

GitHub → Settings → General → **Template repository** anhaken. Dann gibt es
oben den Knopf „Use this template". Das Produkt-Repository selbst sollte
**privat** sein (Settings → General → Danger Zone → Change visibility).

## 1. Repository für den Kunden

1. In diesem Repository: **Use this template → Create a new repository**.
   Name z. B. `prime-shop`, Owner `SDA-services`, **Private**.
2. Im neuen Repository auf dem PC:

   ```
   node tools/shop.mjs new prime "Prime Turkish Supermarket"
   ```

3. `shops/prime/shop.json` ausfüllen: Adresse, Position des Ladens, Farben,
   Liefergebiet, Gebühren, App-Namen, App-IDs (`ae.<firma>.<app>`, nach dem
   ersten Store-Upload endgültig), Löschfrist (`privacy.retentionWeeks`),
   Rechnungsdaten (`invoice`: Firmenname und Adresse laut Handelslizenz,
   15-stellige TRN; ohne TRN gibt es Quittungen ohne VAT).
4. Bilder nach `shops/prime/assets/`: `logo.png` (quadratisch), `icon.png`
   (1024 × 1024, App-Icon), optional `hero.png`.
5. `node tools/shop.mjs check`, dann committen und pushen.
6. Repository-Variable `SHOP` = `prime` setzen.

Updates aus dem Produkt holst du später so ins Kunden-Repository:

```
git remote add product https://github.com/SDA-services/prime-turkish-supermarket.git
git pull product main
```

Kundenspezifische Änderungen an Screens möglichst klein halten, dann gehen
Updates ohne Konflikte durch.

## 2. Cloudflare (Konto des Kunden)

1. Cloudflare-Konto auf den Laden anlegen (oder vom Laden einladen lassen).
2. **Workers Paid** buchen (5 USD/Monat). Der Gratis-Tarif reicht für die
   Passwort- und Verschlüsselungsprüfungen nicht.
3. API-Token anlegen: My Profile → API Tokens → Create Token → Vorlage
   „Edit Cloudflare Workers", zusätzlich Account → **D1 → Edit**. Nur dieses
   eine Konto.
4. **R2 einschalten** (R2 > Enable, bis 10 GB frei): Speicher für die
   Produktbilder. Der Server-Workflow legt den Speicher `<shop>-images` selbst
   an. Ohne R2 gehen im Dashboard nur Bild-Adressen aus dem Internet.
5. Sicherheit im Cloudflare-Dashboard (einmal pro Konto):
   - eigene Domain verbinden (z. B. `api.prime-shop.ae`), SSL/TLS **Full (strict)**
   - **Always Use HTTPS** und **HSTS** an
   - **Bot Fight Mode** an
   - Security → WAF: Rate-Limiting-Regel für `/v1/auth/*` und `/v1/owner/login`
     (z. B. 30 Anfragen pro Minute und IP)
   - Zugriff aufs Cloudflare-Konto nur mit Zwei-Faktor-Login

## 3. GitHub: Variablen und Secrets im Kunden-Repository

Settings → Secrets and variables → Actions.

| Name | Art | Woher |
|---|---|---|
| `SHOP` | Variable | Shop-ID, z. B. `prime` |
| `CLOUDFLARE_ACCOUNT_ID` | Variable | Cloudflare, rechte Seitenleiste im Dashboard |
| `CLOUDFLARE_API_TOKEN` | Secret | Schritt 2.3 |
| `SETUP_KEY` | Secret | beliebiger langer Zufallstext, nur für den ersten Owner-Login |
| `STRIPE_SECRET_KEY`, `STRIPE_PUBLISHABLE_KEY` | Secret | Stripe-Konto **des Ladens** |
| `STRIPE_WEBHOOK_SECRET` | Secret | Stripe → Webhooks → Endpoint `https://<server>/v1/stripe/webhook` |
| `GOOGLE_MAPS_API_KEY` | Secret | Google Cloud, App-Schlüssel (Android + iOS) |
| `GOOGLE_MAPS_SERVER_KEY` | Secret | Google Cloud, Server-Schlüssel (Geocoding) |
| `GOOGLE_MAPS_BROWSER_KEY` | Variable | Google Cloud, Browser-Schlüssel (Dashboard) |
| `APPLE_TEAM_ID`, `APPLE_KEY_ID` | Variable | Apple Developer → Membership / Keys |
| `APPLE_PRIVATE_KEY` | Secret | Inhalt der `.p8`-Datei (Sign in with Apple Key) |
| `FCM_SERVICE_ACCOUNT` | Secret | Firebase > Projekteinstellungen > Dienstkonten > Neuen privaten Schlüssel (ganze JSON-Datei) |
| `API_URL` | Variable | nach dem ersten Server-Lauf (Schritt 6) |

Der **Datenschlüssel** für die Verschlüsselung (`DATA_KEY`) wird beim ersten
Server-Lauf automatisch erzeugt und liegt nur in Cloudflare. Er erscheint nie
in GitHub. Wird der Server gelöscht, sind die verschlüsselten Daten nicht mehr
lesbar.

## 4. Google Cloud (Projekt des Kunden)

1. Projekt anlegen, Rechnungskonto des Ladens verbinden, Budget-Alarm setzen.
2. APIs aktivieren: Maps SDK for Android, Maps SDK for iOS, Maps JavaScript
   API, Geocoding API.
3. Drei Maps-Schlüssel anlegen und einschränken (siehe `shops/README.md`).
4. **Google-Login:** APIs & Services → OAuth consent screen (Name, Logo,
   Datenschutz-Link des Ladens). Dann Credentials → OAuth client ID:
   - **Web application** → ID in `shop.json` als `login.googleServerClientId`
   - **Android** (App-ID + SHA-1 des Signatur-Schlüssels) → nichts eintragen
   - **iOS** (Bundle-ID) → ID als `login.googleIosClientId`

## 4b. Firebase (Push-Nachrichten)

1. console.firebase.google.com > Projekt hinzufügen > das Google-Cloud-Projekt
   des Ladens auswählen (Schritt 4).
2. Vier Apps hinzufügen: Android und iOS für die Kunden-App, Android und iOS
   für die Team-App, jeweils mit der App-ID aus `shop.json`. Die Dateien
   `google-services.json` und `GoogleService-Info.plist` braucht ihr nicht.
3. Aus Projekteinstellungen > Allgemein in `shop.json` unter `push` eintragen:
   Projekt-ID, Sender-ID (Projektnummer), Web-API-Schlüssel und die vier App-IDs
   (`1:…:android:…`, `1:…:ios:…`). Diese IDs sind nicht geheim.
4. Projekteinstellungen > Dienstkonten > neuen privaten Schlüssel erzeugen >
   Inhalt als GitHub-Secret `FCM_SERVICE_ACCOUNT`.
5. Für iPhone: Projekteinstellungen > Cloud Messaging > APNs-Authentifizierungs-
   schlüssel hochladen (Apple Developer > Keys > neuer Key mit „Apple Push
   Notifications service“). Beide App-IDs bei Apple brauchen „Push
   Notifications“.

Ohne Firebase funktionieren die Apps weiter, sie fragen dann alle paar
Sekunden beim Server nach und es gibt keine Nachricht bei geschlossener App.

## 5. Apple (Entwicklerkonto des Ladens)

1. Apple Developer Program auf den Laden (braucht D-U-N-S-Nummer).
2. Identifiers → App ID der Kunden-App mit **Sign in with Apple**.
3. Für Android: **Services ID** anlegen, Sign in with Apple aktivieren,
   Return URL `https://<server>/v1/auth/apple/callback` → ID als
   `login.appleServicesId`.
4. Keys → neuer Key mit Sign in with Apple → `.p8` herunterladen →
   `APPLE_PRIVATE_KEY`, Key-ID → `APPLE_KEY_ID`, Team-ID → `APPLE_TEAM_ID`.
   Damit widerruft der Server den Apple-Login, wenn ein Kunde sein Konto löscht
   (Apple-Vorgabe).
5. Merchant ID für Apple Pay → `apps.appleMerchantId`.

## 6. Ausrollen

1. Actions → **Server** → Run workflow. Die Adresse steht im Schritt
   „Publish the server" → als Variable `API_URL` eintragen.
2. Actions → **Build apps** → Run workflow. Android-Dateien erscheinen unter
   Releases → test-builds. iPhone braucht zusätzlich Signatur und TestFlight
   (Apple-Konto des Ladens).
3. Dashboard unter der Server-Adresse öffnen → „First start" mit `SETUP_KEY` →
   Inhaber-Login anlegen → **Settings → Two-step login einschalten**.
4. Produkte per Excel importieren (Products > Import from Excel; mit
   „Excel“ die aktuelle Liste als Vorlage herunterladen), Bilder im Produkt
   hochladen, Fahrer anlegen. Testbestellung mit Stripe-Testkarte bis zur
   Lieferung: dann erscheint die Rechnung in der App und unter Invoices.
5. Vor dem Start: Stripe auf Live-Schlüssel, `TEST_PAYMENTS=false`,
   `DEMO_BUILD=false`.

## Was der Kunde anpassen kann und was du anpasst

| Was | Wo | Wer |
|---|---|---|
| Ladenname, Liefergebühr, Öffnen/Schließen, Produkte (auch per Excel), Produktbilder, Fahrer, Rechnungsliste | Dashboard | Laden |
| Farben, Texte, Logo, App-Icon, Liefergebiet, Löschfrist, App-Namen, Rechnungsdaten (TRN), Firebase-IDs | `shops/<id>/` | SDA |
| Eigene Screens, andere Anordnung, neue Funktionen | Code im Kunden-Repository | SDA |
