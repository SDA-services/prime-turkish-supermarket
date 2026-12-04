# Server (Backend)

Die gemeinsame Stelle, über die Kunden-App, Fahrer-App und Dashboard Daten
austauschen: Produkte, Bestellungen, Team-Konten, Standort, Chat, Kennzahlen.
Läuft auf Cloudflare Workers, die Daten liegen in einer D1-Datenbank.

## Stand

Erste Version. Sie ist lokal getestet (`npm test`, 46 Prüfungen über eine ganze
Bestellung hinweg), aber **noch nicht veröffentlicht** und **noch nicht mit den
Apps verbunden**.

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

Noch nicht enthalten:

- Bezahlen (Stripe): Bestellungen gelten bis dahin als Testbestellungen
- Kundenkonten (Anmelden mit Apple / Google)
- Push-Nachrichten und Anrufe
- Live-Aktualisierung ohne Nachfragen: Die Apps müssen bisher alle paar
  Sekunden neu abfragen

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
| Laden | `POST /v1/owner/orders/:id/assign`, `/cancel` | Fahrer zuweisen, stornieren |
| Laden | `GET`/`POST /v1/owner/products`, `PATCH /products/:id` | Bestand und Produkte |
| Laden | `GET`/`POST /v1/owner/staff`, `PATCH /staff/:id`, `POST /staff/:id/reset-password` | Team-Konten |
| Laden | `GET`/`POST /v1/owner/staff/:id/messages` | Chat mit einem Fahrer |
| Laden | `GET /v1/owner/kpis?range=today\|d7\|d30` | Kennzahlen |

Die Geschäftslogik steht in `src/index.js`, Passwörter und Anmeldung in
`src/lib.js`, die Tabellen in `migrations/`.
