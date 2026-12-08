# Server (Backend)

Die gemeinsame Stelle, über die Kunden-App, Fahrer-App und Dashboard Daten
austauschen: Produkte, Bestellungen, Team-Konten, Standort, Chat, Kennzahlen.
Läuft auf Cloudflare Workers, die Daten liegen in einer D1-Datenbank.
Ein Server gehört zu genau einem Shop (White Label): Name, Währung, Zeitzone,
Liefergebiet und Bestellnummern kommen aus `shops/<id>/shop.json`
(Variable `SHOP_CONFIG`, siehe `src/shop.js`). Der Server liefert auch das
Laden-Dashboard aus (`store-dashboard/web`): `/` ist das Dashboard, `/v1/...`
die Schnittstelle.

**Vorführung auf dem eigenen PC:** `npm run demo` (oder `npm run demo -- <shop-id>`),
siehe `shops/README.md`.

## Stand

Lokal getestet (`npm test`: 55 Prüfungen über eine ganze Bestellung,
Shop-Einstellungen und Adresssuche, 39 Prüfungen zum Bezahlen), aber **noch
nicht veröffentlicht**. Kunden-App, Team-App und Dashboard sind angebunden.

Neu für White Label und Karten:

| Schnittstelle | Zweck |
|---|---|
| `GET /v1/config` | öffentliche Shop-Einstellungen (Name, Farben, Währung, Ladenposition, Liefergebiet) |
| `GET /v1/geo/reverse?lat=&lng=` | Position → Straße (Google Geocoding, braucht `GOOGLE_MAPS_SERVER_KEY`) |
| `GET /v1/geo/search?q=` | Adresssuche rund um den Laden |
| `GET/POST /v1/owner/categories` | Kategorien fürs Dashboard |

Bestellungen außerhalb des Liefergebiets (`delivery.radiusKm`) lehnt der
Server ab (`outside_area`).

Enthalten:

- Katalog mit Bestand; Preise kommen immer vom Server, nie aus der App
- Bestellung anlegen: Bestand wird in einem Schritt reserviert, ist etwas
  ausverkauft, wird die ganze Bestellung abgelehnt
- Bestellung verfolgen über einen geheimen Link-Schlüssel (kein Kundenkonto nötig)
- Team: Anmeldung mit Mitarbeiter-ID, Bestellung bestätigen oder abgeben, packen
  (abhaken, ersetzen, streichen), losfahren, Standort senden, ankommen,
  übergeben, Problem melden, Rückmeldung geben
- Chat Kunde–Fahrer und Laden–Fahrer
- Ladenbesitzer: Bestellungen, Fahrer zuweisen, stornieren, Bestand ändern,
  Produkte anlegen, Team-Konten anlegen/sperren, Passwort zurücksetzen,
  Fahrer-Standorte, Kennzahlen, Laden öffnen/schließen
- Sicherheit: Passwörter nur als Hash, Sperre nach fünf falschen Passwörtern,
  gesperrte Konten fliegen sofort raus, Fahrer sehen nur eigene Bestellungen

- Bezahlen über Stripe (siehe unten)

Noch nicht enthalten:

- Kundenkonten (Anmelden mit Apple / Google)
- Push-Nachrichten und Anrufe
- Live-Aktualisierung ohne Nachfragen: Die Apps müssen bisher alle paar
  Sekunden neu abfragen

## Bezahlen (Stripe)

Ablauf:

1. Kunde bestellt: Der Server legt die Bestellung an, reserviert den Bestand
   und lässt Stripe den Betrag auf der Karte **reservieren** (noch nicht abbuchen).
2. In der App öffnet sich Stripes Zahlfenster: Karte, Google Pay, Apple Pay.
3. Der Server fragt bei Stripe nach, ob bezahlt wurde. Erst dann sehen die
   Fahrer die Bestellung.
4. Fahrer drückt „Gepackt“: Der **tatsächliche Betrag** wird abgebucht, also
   ohne gestrichene Artikel. Den Rest gibt Stripe von selbst frei.
5. Storno vor dem Packen gibt die Reservierung frei; nach dem Packen wird erstattet.
6. Nach der Abbuchung erstattet nur der Ladenbesitzer, ganz oder teilweise,
   mit Grund (`POST /v1/owner/orders/:id/refund`).
7. Nicht bezahlte Bestellungen verfallen nach 30 Minuten, ihr Bestand wird frei
   (Zeitplan alle 10 Minuten).

Einstellungen (GitHub → Settings → Secrets and variables → Actions):

| Name | Art | Inhalt |
|---|---|---|
| `STRIPE_SECRET_KEY` | Secret | geheimer Schlüssel, `sk_test_…` zum Testen |
| `STRIPE_PUBLISHABLE_KEY` | Variable oder Secret | öffentlicher Schlüssel, `pk_test_…` |
| `STRIPE_WEBHOOK_SECRET` | Secret, optional | `whsec_…` eines Webhooks auf `<Server>/v1/stripe/webhook` |
| `ALLOW_LIVE_PAYMENTS` | Variable | erst `yes`, wenn echte Zahlungen gewollt sind |

Ohne `STRIPE_SECRET_KEY` läuft der Server weiter mit Testbestellungen ohne
Zahlung. Ein Live-Schlüssel (`sk_live_…`) wird abgelehnt, solange
`ALLOW_LIVE_PAYMENTS` nicht `yes` ist. Für den echten Betrieb werden nur die
Schlüssel gegen die aus dem Stripe-Konto des Ladens getauscht.

Geprüft wird der Ablauf mit einem nachgebauten Stripe (`test/mock-stripe.mjs`,
39 Prüfungen). Gegen das echte Stripe-Testkonto lief er noch nicht.

## Veröffentlichen

1. **Workers-Tarif:** Der kostenlose Tarif reicht nicht, weil das sichere
   Prüfen eines Passworts mehr Rechenzeit braucht, als er pro Anfrage erlaubt
   (10 ms). Es braucht den bezahlten Workers-Tarif.
2. Im Cloudflare-Konto ein API-Token anlegen, das Workers und D1 bearbeiten darf.
3. Im GitHub-Repository unter *Settings → Secrets and variables → Actions*
   drei Secrets anlegen: `CLOUDFLARE_API_TOKEN`, `CLOUDFLARE_ACCOUNT_ID` und
   `SETUP_KEY` (ein langer, selbst gewählter Zufallstext).
4. Den Workflow „Server“ starten. Er legt die Datenbank an, spielt die
   Tabellen ein und veröffentlicht den Server.
5. Einmalig das Konto des Ladenbesitzers anlegen: `POST /v1/setup` mit
   `setupKey`, `email`, `password` (mindestens 10 Zeichen), `storeName`.
   Das geht nur ein einziges Mal.

Der Veröffentlichungs-Teil des Workflows ist noch nie gelaufen, weil die
Secrets fehlen. Beim ersten Mal kann daran noch etwas nachzubessern sein.

## Lokal ausprobieren

```
npm install
npm test          # startet den Server mit leerer Testdatenbank und prüft alles
npm run db:local  # Tabellen und Beispielkatalog in die lokale Datenbank
npm run dev       # Server auf http://localhost:8787
```

## Schnittstellen

Alle Antworten sind JSON. Geld steht in Fils (1/100 AED), Zeiten in UTC.
Fehler haben die Form `{"error": {"code": "...", "message": "..."}}`.

| Für | Adresse | Zweck |
|---|---|---|
| Kunde | `GET /v1/catalog` | Laden, Kategorien, Produkte |
| Kunde | `POST /v1/orders` | Bestellung anlegen, liefert `trackingToken` |
| Kunde | `GET /v1/orders/:id` | Status und Fahrer-Standort (Header `x-tracking-token`) |
| Kunde | `POST /v1/orders/:id/payment` | nach dem Zahlfenster: Zahlung bei Stripe prüfen |
| Kunde | `POST /v1/orders/:id/abandon` | Zahlfenster abgebrochen: Bestellung verwerfen |
| Kunde | `GET`/`POST /v1/orders/:id/messages` | Chat mit dem Fahrer |
| Team | `POST /v1/staff/login`, `/logout` | Anmelden mit Mitarbeiter-ID |
| Team | `GET`/`PATCH /v1/staff/me` | Profil, online, Standort teilen, Anrufe |
| Team | `POST /v1/staff/location` | Standort senden |
| Team | `GET /v1/staff/orders` | neue, eigene aktive und heute erledigte Bestellungen |
| Team | `POST /v1/staff/orders/:id/confirm` `decline` `packed` `start` `arrive` `complete` `unreachable` `problem` `feedback` | Schritte einer Bestellung |
| Team | `POST /v1/staff/orders/:id/items/:productId` | abhaken, ersetzen, streichen |
| Team | `GET`/`POST /v1/staff/chats/:chat` | Chat (`store` oder Bestell-ID) |
| Laden | `POST /v1/setup` | erstes Besitzer-Konto, nur einmal |
| Laden | `POST /v1/owner/login`, `/logout` | Anmelden im Dashboard |
| Laden | `GET`/`PATCH /v1/owner/store` | Laden offen/zu, Liefergebühr |
| Laden | `GET /v1/owner/orders`, `/orders/:id` | Bestellungen |
| Laden | `POST /v1/owner/orders/:id/assign`, `/cancel` | Fahrer zuweisen, stornieren (gibt Reservierung frei bzw. erstattet) |
| Laden | `POST /v1/owner/orders/:id/refund` | erstatten: `amount` in Fils (leer = Rest), `reason` |
| Laden | `POST /v1/owner/orders/:id/payment/sync` | Zahlungsstand bei Stripe neu abfragen |
| Stripe | `POST /v1/stripe/webhook` | Zahlungsmeldungen von Stripe (mit Signaturprüfung) |
| Laden | `GET`/`POST /v1/owner/products`, `PATCH /products/:id` | Bestand und Produkte |
| Laden | `GET`/`POST /v1/owner/staff`, `PATCH /staff/:id`, `POST /staff/:id/reset-password` | Team-Konten |
| Laden | `GET`/`POST /v1/owner/staff/:id/messages` | Chat mit einem Fahrer |
| Laden | `GET /v1/owner/kpis?range=today\|d7\|d30` | Kennzahlen |

Die Geschäftslogik steht in `src/index.js`, das Bezahlen in `src/payments.js`,
Passwörter und Anmeldung in `src/lib.js`, die Tabellen in `migrations/`.
