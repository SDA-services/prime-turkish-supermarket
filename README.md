# prime-turkish-supermarket

Lebensmittel-Lieferung in Dubai, in drei zusammengehörigen Teilen. In den Entwürfen heißt die App noch „baqala"; das ist nur ein Arbeitsname.

| Teil | Für wen | Ordner | Stand |
|---|---|---|---|
| 1. Kunden-App | Kunden, iPhone und Android | `customer-app/` | Klick-Prototyp fertig. Flutter-Code vorhanden, aber noch nie gestartet. |
| 2. Fahrer-App | Fahrer und Ladenmitarbeiter | `driver-app/` | Klick-Prototyp fertig. Flutter-Code fehlt noch. |
| 3. Laden-Dashboard | Ladenbesitzer, nur PC | `store-dashboard/` | Klick-Prototyp fertig. Echte Umsetzung fehlt noch. |

Alles ist bisher **nur Oberfläche mit Beispieldaten**. Es gibt noch keinen Server: Die drei Teile tauschen keine Daten aus, es wird nichts gespeichert und nichts abgebucht.

## Was liegt wo

```
customer-app/
  flutter/          Flutter-Projekt der Kunden-App (eigene README mit den Schritten für Windows)
  prototype/        Klick-Prototyp als fertige Webseite
  prototype-src/    Quelle des Prototyps und das Skript, das ihn baut
driver-app/
  prototype/
  prototype-src/
store-dashboard/
  prototype/
  prototype-src/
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
  - auf dem eigenen Windows-Rechner (Android), siehe `customer-app/flutter/README.md`
  - über einen Cloud-Dienst mit gemieteten Macs (nötig für die iPhone-App), der direkt mit diesem Repository verbunden wird
- **Cloudflare** kann mit demselben Repository verbunden werden, um Webseiten daraus zu veröffentlichen (Prototypen, später das Dashboard).

## Was noch fehlt

- Flutter-Code für die Fahrer-App
- Entscheidung, womit das Dashboard gebaut wird (Web-Anwendung oder Flutter)
- Ein gemeinsamer Server mit Datenbank, damit Bestellungen, Bestand, Konten und Standorte zwischen den drei Teilen fließen
- Echte Anmeldung, echte Zahlung (Stripe), echte Karte (Google Maps), Anrufe über einen Telefonie-Anbieter
- Der endgültige Name und das Logo anstelle von „baqala"
- Eigene Produktfotos

## Lizenzen

- **Produktfotos** (Obst, Gemüse, Datteln, Nüsse): Fruits-360 von Mihai Oltean, CC BY-SA 4.0, github.com/fruits-360. Verändert: freigestellt, auf weißes Quadrat gesetzt, Schatten ergänzt. Nur Platzhalter; vor dem Start durch eigene Fotos ersetzen. Die übrigen Produkt- und Kategoriebilder sind eigene Illustrationen.
- **Schrift Nunito:** SIL Open Font License 1.1. Der Lizenztext liegt jeweils neben der Schriftdatei (`Nunito-OFL.txt`). Die Datei `Nunito-ExtraBold.ttf` ist ein fester Schnitt (Stärke 800) aus der variablen Originalschrift.
