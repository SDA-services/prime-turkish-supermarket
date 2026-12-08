# Grocery White Label (SDA Services)

Lebensmittel-Lieferung als **White-Label-Produkt**: ein Code, pro Kunde (Laden) eine Einstellungsdatei. Drei zusammengehörige Teile plus Server. Der Demo-Shop heißt „baqala".

| Teil | Für wen | Ordner | Stand |
|---|---|---|---|
| 1. Kunden-App | Kunden, iPhone und Android | `customer-app/` | Flutter. Login mit Apple oder Google, Produkte vom Server, Adresse mit Google-Karte und Suche, Bezahlen über Stripe, Live-Verfolgung mit Fahrerposition, Chat mit dem Fahrer, Konto selbst löschen. |
| 2. Team-App | Fahrer und Packer | `driver-app/` | Flutter. Login, Bestellungen annehmen, packen (ersetzen/entfernen), liefern, Standort teilen, Navigation in Google Maps, Chat, Anruf. |
| 3. Laden-Dashboard | Ladenbesitzer, PC | `store-dashboard/web/` | Web-App. Bestellungen live mit Ton, Fahrer zuweisen, stornieren, erstatten, Produkte und Bestand, Team-Konten, Kennzahlen, Live-Karte, Zwei-Faktor-Login, Aktivitätsprotokoll, Datenschutz. |
| 4. Server | alle drei Teile | `backend/` | Cloudflare Workers + D1 + R2; 114 + 42 automatische Prüfungen. Liefert auch das Dashboard aus. |
| Shops | SDA | `shops/` | Eine `shop.json` pro Kunde: Name, Farben, Währung, Liefergebiet, App-IDs. Anleitung: `shops/README.md`. |

Ohne Server zeigen die Apps **Beispieldaten**. Mit Server (fest eingebaut über `API_URL` oder in der App eingestellt) läuft alles echt.

## Sicherheit und Datenschutz

- Kunden melden sich nur mit **Apple oder Google** an; der Server prüft die Anmeldung selbst.
- Name, Telefon, Adresse, Kartenposition, Notizen und Chats sind **verschlüsselt** gespeichert (AES-256). Der Schlüssel liegt nur in Cloudflare.
- Nach `privacy.retentionWeeks` Wochen (Standard 8) löscht der Server diese Daten aus abgeschlossenen Bestellungen. Das Kundenkonto bleibt, der Kunde kann sich weiter anmelden.
- Der Kunde kann sein **Konto in der App löschen**: Konto, Logins und alle Personendaten seiner Bestellungen werden entfernt, der Apple-Login wird widerrufen.
- Ladenbesitzer: Zwei-Faktor-Login, Aktivitätsprotokoll. Begrenzte Anmeldeversuche, Sicherheits-Header, kein Zugriff fremder Websites.

Das ersetzt keine Rechtsberatung: Datenschutzerklärung, Aufbewahrungsfristen für die Buchhaltung und Löschfrist mit dem Laden und einem Anwalt in den VAE abstimmen.

## Neuer Kunde

Schritt für Schritt in `NEUER-KUNDE.md`: eigenes Repository, eigenes Cloudflare, eigene Stripe-, Google- und Apple-Konten.

## Vorführen auf dem eigenen PC

```
cd backend
npm install
npm run demo
```

Danach im Browser `http://localhost:8787` öffnen (Dashboard). Logins stehen in `demo-logins.txt`. Handys im selben WLAN verbinden sich über die angezeigte Adresse; Einzelheiten in `shops/README.md`.

## Android-Testversionen

Jede Änderung am Code baut GitHub automatisch (`.github/workflows/build-apps.yml`). Die neuesten Android-Dateien liegen hier:

- Kunden-App: https://github.com/SDA-services/prime-turkish-supermarket/releases/download/test-builds/baqala-customer.apk
- Fahrer-App: https://github.com/SDA-services/prime-turkish-supermarket/releases/download/test-builds/baqala-team.apk

Auf dem Android-Handy öffnen und installieren. Vor einer neueren Version die alte App löschen, weil jede Testdatei anders signiert ist. Fürs iPhone prüft der Build nur, ob der Code kompiliert; eine installierbare iPhone-Version braucht ein Apple-Entwicklerkonto.

## Was liegt wo

```
customer-app/
  flutter/          Flutter-Projekt der Kunden-App
  prototype/        Klick-Prototyp als fertige Webseite
  prototype-src/    Quelle des Prototyps und das Skript, das ihn baut
driver-app/
  flutter/          Flutter-Projekt der Fahrer-App
  prototype/
  prototype-src/
store-dashboard/
  web/              das echte Dashboard (wird vom Server ausgeliefert)
  prototype/
  prototype-src/
backend/            Server für alle drei Teile (Cloudflare Workers + D1), eigene README
shops/              Einstellungen pro Kunde (White Label), Anleitung in shops/README.md
tools/shop.mjs      neuen Shop anlegen, prüfen, in Apps und Server übernehmen
.github/workflows/  automatischer Build der Apps, Test und Veröffentlichung des Servers
```

## Klick-Prototypen ansehen

Jeder Ordner `prototype/` ist eine fertige Webseite: `index.html` plus Bilder und Schrift. Er lässt sich so, wie er ist, als Website veröffentlichen, zum Beispiel über Cloudflare Pages.

Lokal öffnet man ihn am zuverlässigsten über einen kleinen Webserver: im Ordner `prototype/` den Befehl `python -m http.server` ausführen und im Browser `http://localhost:8000` aufrufen.

Änderungen macht man in `prototype-src/page.src.html` und baut danach neu:

```
cd customer-app/prototype-src
python3 build.py
```

## Wie GitHub, Flutter und die Apps zusammenhängen

- **GitHub** ist der Ablageort für den Code. Hier liegt alles.
- **Flutter** ist kein Ablageort, sondern das Werkzeug, mit dem aus dem Code die Apps für iPhone und Android gebaut werden. Zu Flutter wird nichts hochgeladen.
- **Bauen** kann man auf zwei Wegen, beide holen sich den Code von GitHub:
  - automatisch auf GitHub bei jeder Änderung (Android-Testdatei und iPhone-Prüfung), siehe oben
  - auf dem eigenen Windows-Rechner (Android), siehe `customer-app/flutter/README.md`
- **Cloudflare** kann mit demselben Repository verbunden werden, um Webseiten daraus zu veröffentlichen (Prototypen, später das Dashboard).

## Rechnungen, Push, Bestand

- **Abrechnung nach Gewicht:** Der Packer trägt die tatsächliche Menge ein (1,3 statt 2 kg). Die Karte wird erst nach dem Packen belastet, und zwar nur für das Gepackte. Erstattungen sind dafür nicht nötig.
- **Rechnung:** Nach der Lieferung erstellt der Server eine vereinfachte Steuerrechnung ohne Personendaten (ohne TRN eine Quittung). Der Kunde sieht sie in der App als PDF, der Laden unter Invoices (Druck/PDF, CSV für den Steuerberater). Eine Erstattung durch den Laden ergibt eine Gutschrift.
- **Push-Nachrichten** über Firebase: neue Bestellung an die Fahrer, Status und Chat an den Kunden.
- **Produkte per Excel** importieren und exportieren, **Produktbilder** direkt im Dashboard hochladen (Cloudflare R2).
- **Bestand:** Ohne Kassenanbindung pflegt der Laden „ausverkauft“ im Dashboard oder lädt die Bestandsliste der Kasse per Excel hoch. Fehlt beim Packen etwas, wird es ersetzt, entfernt oder weniger gepackt.

## Was noch fehlt

- Konten pro Kunde: Cloudflare (Workers Paid, R2), Google Cloud (Maps, Google-Login), Firebase (Push), Apple Developer (Sign in with Apple, Push, iPhone-Version), Stripe.
- iPhone: Veröffentlichung braucht Signatur und TestFlight.
- Kassenanbindung (je nach Kassensystem des Ladens).
- Anrufe ohne sichtbare Telefonnummer.
- Datenschutzerklärung und Nutzungsbedingungen des Ladens in der App verlinken.
- E-Invoicing der VAE (ab 2027 schrittweise): mit dem Steuerberater klären, ob es für Verkäufe an Endkunden gilt.

## Lizenzen

- **Produktfotos** (Obst, Gemüse, Datteln, Nüsse): Fruits-360 von Mihai Oltean, CC BY-SA 4.0, github.com/fruits-360. Verändert: freigestellt, auf weißes Quadrat gesetzt, Schatten ergänzt. Nur Platzhalter; vor dem Start durch eigene Fotos ersetzen. Die übrigen Produkt- und Kategoriebilder sind eigene Illustrationen.
- **Schrift Nunito:** SIL Open Font License 1.1. Der Lizenztext liegt jeweils neben der Schriftdatei (`Nunito-OFL.txt`). Die Datei `Nunito-ExtraBold.ttf` ist ein fester Schnitt (Stärke 800) aus der variablen Originalschrift.
