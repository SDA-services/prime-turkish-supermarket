# baqala – Lebensmittel-App für Dubai (Flutter)

Eine App für iPhone **und** Android aus einem gemeinsamen Code. Sie zeigt alle Screens aus dem Design: Willkommen und Anmeldung, Shop, Kategorie, Produkt, Warenkorb, Lieferzeit, Adresse, Bezahlen, Tracking.

**Stand:** reine Oberfläche (UI). Man kann sich durchklicken, Produkte in den Warenkorb legen, Lieferzeit wählen und bis zum Tracking gehen. Echte Anmeldung, echte Karte und echte Zahlung sind noch nicht angeschlossen (siehe unten).

**Wichtig:** Der Code wurde ohne Flutter-Werkzeuge geschrieben und nur auf Schreibfehler geprüft, nicht gestartet. Zeigt der erste Start einen Fehler, schick den roten Text an Claude – das ist dann meist eine Kleinigkeit.

## Auf Windows starten (Android)

1. **Flutter installieren.** Auf docs.flutter.dev unter „Get started" Windows und Android wählen und der Anleitung folgen. Dabei wird auch Android Studio installiert; es bringt das Test-Handy am Bildschirm (Emulator) mit.
2. **Prüfen.** Ein Terminal öffnen und `flutter doctor` eingeben. Bei „Flutter" und „Android toolchain" sollte ein Haken stehen.
3. **Code holen** (von GitHub herunterladen oder klonen) und im Ordner `customer-app/flutter` ein Terminal öffnen.
4. **Plattform-Ordner erzeugen** (einmalig):

   ```
   flutter create --project-name baqala --org ae.baqala --platforms android,ios .
   ```

   Der Punkt am Ende gehört dazu. Der Befehl legt die Ordner `android` und `ios` an und lässt den vorhandenen Code unverändert.
5. **Pakete laden:** `flutter pub get`
6. **Starten.** In Android Studio unter „Device Manager" ein Test-Handy starten oder ein Android-Handy per USB anschließen (USB-Debugging einschalten). Dann:

   ```
   flutter run
   ```

Nach einer Änderung im Code im Terminal `r` drücken: Die App lädt in etwa einer Sekunde neu.

### Wenn etwas nicht klappt

- **Fehler zu `material_ui`:** `flutter pub add material_ui` ausführen, dann wieder `flutter run`. Bei aktuellem Flutter liegen die Material-Bausteine in diesem eigenen Paket.
- **Flutter ist älter als 3.47:** `flutter upgrade` ausführen.
- **Kein Gerät gefunden:** `flutter devices` zeigt, was Flutter sieht.

## iPhone ohne Mac

Eine iPhone-App lässt sich nur mit Apples Werkzeug Xcode bauen, und Xcode läuft nur auf dem Mac. Ohne eigenen Mac geht es über einen Cloud-Dienst (zum Beispiel Codemagic): Der Dienst baut die App auf einem gemieteten Mac und lädt sie zu Apple hoch. Auf dem iPhone wird sie dann über Apples App „TestFlight" installiert.

Dafür braucht es:

- ein Apple-Developer-Konto (99 US-Dollar pro Jahr),
- den Code in einem Git-Speicher (zum Beispiel GitHub), auf den der Cloud-Dienst zugreift,
- ein iPhone zum Testen.

Diesen Weg hat Claude nicht ausprobiert. Die Einrichtung der Signatur ist beim ersten Mal fummelig. Fehler, die nur auf dem iPhone auftreten, lassen sich ohne Mac nur über neue Cloud-Builds eingrenzen.

Für den Google Play Store braucht es ein Entwicklerkonto (einmalig 25 US-Dollar).

## Was echt ist und was Platzhalter

| Bereich | Stand |
|---|---|
| Warenkorb, Mengen, Summen, Gratis-Lieferung ab AED 30 | funktioniert (nur im Speicher, nach Neustart leer) |
| Lieferzeit: sofort oder Zeitfenster | funktioniert |
| Kategorien wechseln, ähnliche Produkte, Merkliste | funktioniert |
| Produkte und Preise | Beispieldaten in `lib/models.dart` |
| Anmeldung (Apple, Google, Samsung, E-Mail) | nur Oberfläche, jeder Knopf öffnet den Shop |
| Karte bei Adresse und Tracking | gezeichneter Platzhalter, kein Google Maps |
| Bezahlen | nur Oberfläche, es wird nichts abgebucht |
| Tracking | feste Beispielwerte |

### Was je Plattform anders ist

- **Anmeldung:** iPhone zeigt „Sign in with Apple", Android „Sign in with Google". Samsung-Konto auf beiden.
- **Bezahlen:** iPhone zeigt Apple Pay, Android Google Pay und Samsung Pay.
- **Schrift:** Fließtext in der Systemschrift (iPhone: San Francisco, Android: Roboto). Überschriften in Nunito.

### Vor einer Veröffentlichung nötig

- **Zahlung:** Stripe anschließen (Paket `flutter_stripe`) plus ein kleiner Server, der die Zahlung anlegt. Stripe bietet in den VAE Karten, Apple Pay und Google Pay an, aber kein Samsung Pay. Samsung-Handys können mit Google Pay zahlen. Für echtes Samsung Pay bräuchte es einen zweiten Zahlungsanbieter.
- **Apple-Regeln:** Der Apple-Pay-Knopf muss Apples eigener Knopf sein, kein nachgebauter. Auch für „Sign in with Apple" macht Apple Vorgaben zum Aussehen des Knopfes.
- **Karte:** Google Maps anschließen (Paket `google_maps_flutter`, braucht einen API-Schlüssel von Google) und `MapPlaceholder` ersetzen.
- **Daten:** Produkte, Bestellungen und Konten über einen Server laden und speichern.
- **Fotos:** eigene Produktfotos einsetzen (siehe Lizenzen).

## Wo man was ändert

| Was | Datei |
|---|---|
| Produkte, Preise, Kategorien | `lib/models.dart` |
| Farben, Schriften, wiederkehrende Bausteine (Knöpfe, Karten) | `lib/theme.dart` |
| Warenkorb-Regeln (Liefergebühr, Zeitfenster) | `lib/cart.dart` |
| Einzelne Screens | `lib/screens/` |
| Bilder | `assets/images/` (Produkte: `prod-<id>.jpg`, Kategorien: `cat-<id>.png`) |
| Icons | `assets/icons/` (schwarze PNGs, werden in der App eingefärbt) |

## Lizenzen

- **Produktfotos** (Obst, Gemüse, Datteln, Nüsse): Fruits-360 von Mihai Oltean, CC BY-SA 4.0, github.com/fruits-360. Verändert: freigestellt, auf weißes Quadrat gesetzt, Schatten ergänzt. Nur Platzhalter; vor dem Start durch eigene Fotos ersetzen. Backwaren, Fleisch, Milchprodukte und Getränke sind Illustrationen.
- **Schrift Nunito:** SIL Open Font License 1.1, Text in `assets/fonts/Nunito-OFL.txt`. Die Datei `Nunito-ExtraBold.ttf` ist ein fester Schnitt (Stärke 800) aus der variablen Originalschrift.
