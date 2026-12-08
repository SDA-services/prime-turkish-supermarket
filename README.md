# prime-turkish-supermarket

Lebensmittel-Lieferung als **White-Label-Produkt**: ein Code, pro Kunde (Laden) eine Einstellungsdatei. Drei zusammengehörige Teile plus Server. Der Demo-Shop heißt „baqala".

| Teil | Für wen | Ordner | Stand |
|---|---|---|---|
| 1. Kunden-App | Kunden, iPhone und Android | `customer-app/` | Flutter. Produkte vom Server, Adresse mit Google-Karte und Suche, Bezahlen über Stripe, Live-Verfolgung mit Fahrerposition, Chat mit dem Fahrer. |
| 2. Team-App | Fahrer und Packer | `driver-app/` | Flutter. Login, Bestellungen annehmen, packen (ersetzen/entfernen), liefern, Standort teilen, Navigation in Google Maps, Chat, Anruf. |
| 3. Laden-Dashboard | Ladenbesitzer, PC | `store-dashboard/web/` | Web-App. Bestellungen live mit Ton, Fahrer zuweisen, stornieren, erstatten, Produkte und Bestand, Team-Konten, Kennzahlen, Live-Karte, Einstellungen. |
| 4. Server | alle drei Teile | `backend/` | Läuft lokal und auf Cloudflare; 55 + 39 automatische Prüfungen. Liefert auch das Dashboard aus. |
| Shops | SDA | `shops/` | Eine `shop.json` pro Kunde: Name, Farben, Währung, Liefergebiet, App-IDs. Anleitung: `shops/README.md`. |

Ohne Server zeigen die Apps **Beispieldaten**. Mit Server (fest eingebaut über `API_URL` oder in der App eingestellt) läuft alles echt.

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

## Was noch fehlt

- Google-Maps-Schlüssel (App, Browser, Server), siehe `shops/README.md`. Ohne sie: gezeichnete Karte in den Apps, OpenStreetMap im Dashboard, Adresse wird eingetippt
- Server veröffentlichen (Cloudflare Workers Paid oder AWS in der Region VAE, noch offen)
- Anrufe ohne sichtbare Telefonnummer (Telefonie-Anbieter) und Push-Nachrichten; bisher normale Anrufe und Abfrage alle paar Sekunden
- Produktfotos hochladen (bisher Foto-Adresse im Dashboard eintragen)
- Kundenkonten in der Kunden-App (Login per Apple/Google/TikTok ist nur Oberfläche)
- Entwicklerkonten bei Apple und Google auf den Namen des jeweiligen Ladens (D-U-N-S-Nummer); erst damit iPhone-Testversion und Store-Veröffentlichung
- Logo, App-Icon und eigenes Design pro Kunde

## Lizenzen

- **Produktfotos** (Obst, Gemüse, Datteln, Nüsse): Fruits-360 von Mihai Oltean, CC BY-SA 4.0, github.com/fruits-360. Verändert: freigestellt, auf weißes Quadrat gesetzt, Schatten ergänzt. Nur Platzhalter; vor dem Start durch eigene Fotos ersetzen. Die übrigen Produkt- und Kategoriebilder sind eigene Illustrationen.
- **Schrift Nunito:** SIL Open Font License 1.1. Der Lizenztext liegt jeweils neben der Schriftdatei (`Nunito-OFL.txt`). Die Datei `Nunito-ExtraBold.ttf` ist ein fester Schnitt (Stärke 800) aus der variablen Originalschrift.
