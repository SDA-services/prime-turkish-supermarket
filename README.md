# prime-turkish-supermarket

Lebensmittel-Lieferung in Dubai, in drei zusammengehörigen Teilen. In den Entwürfen heißt die App noch „baqala"; das ist nur ein Arbeitsname.

| Teil | Für wen | Ordner | Stand |
|---|---|---|---|
| 1. Kunden-App | Kunden, iPhone und Android | `customer-app/` | Flutter-App läuft: wird auf GitHub geprüft und gebaut, Android-Testdatei vorhanden. Beispieldaten. |
| 2. Fahrer-App | Fahrer und Ladenmitarbeiter | `driver-app/` | Flutter-App geschrieben, wird im selben Build geprüft und gebaut. Beispieldaten. |
| 3. Laden-Dashboard | Ladenbesitzer, nur PC | `store-dashboard/` | Klick-Prototyp fertig. Echte Web-App fehlt noch. |
| 4. Server | alle drei Teile | `backend/` | Erste Version mit Bezahlen über Stripe (Testmodus), lokal getestet. Noch nicht veröffentlicht. |

Ohne die Variable `API_URL` zeigen die Apps **Beispieldaten**. Mit ihr bestellt die Kunden-App beim Server und bezahlt über Stripe; Fahrer-App und Dashboard sind noch nicht mit dem Server verbunden. Anmeldung, Karte, Anrufe und Push-Nachrichten sind Platzhalter.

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
  prototype/
  prototype-src/
backend/            Server für alle drei Teile (Cloudflare Workers + D1), eigene README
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

- Die Apps mit dem Server verbinden, damit echte Bestellungen statt Beispieldaten fließen
- Den Server veröffentlichen: Cloudflare-Zugang und bezahlter Workers-Tarif, siehe `backend/README.md`
- Das Dashboard als echte Web-Anwendung (bisher Klick-Prototyp)
- Echte Anmeldung, Zahlung (Stripe), Karte (Google Maps), Push-Nachrichten, Anrufe über einen Telefonie-Anbieter
- Entwicklerkonten bei Apple und Google auf den Namen des Ladens (dafür braucht der Laden eine D-U-N-S-Nummer); erst damit gibt es eine iPhone-Testversion und die Store-Veröffentlichung
- Der endgültige Name und das Logo anstelle von „baqala". Die App-Kennung (`ae.baqala.…`, in `.github/workflows/build-apps.yml` und den Ordnern `android/` und `ios/`) muss vor dem ersten Store-Upload feststehen, danach lässt sie sich nicht mehr ändern
- Eigene Produktfotos

## Lizenzen

- **Produktfotos** (Obst, Gemüse, Datteln, Nüsse): Fruits-360 von Mihai Oltean, CC BY-SA 4.0, github.com/fruits-360. Verändert: freigestellt, auf weißes Quadrat gesetzt, Schatten ergänzt. Nur Platzhalter; vor dem Start durch eigene Fotos ersetzen. Die übrigen Produkt- und Kategoriebilder sind eigene Illustrationen.
- **Schrift Nunito:** SIL Open Font License 1.1. Der Lizenztext liegt jeweils neben der Schriftdatei (`Nunito-OFL.txt`). Die Datei `Nunito-ExtraBold.ttf` ist ein fester Schnitt (Stärke 800) aus der variablen Originalschrift.
