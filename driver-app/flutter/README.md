# baqala Team – Flutter-Projekt (Fahrer und Ladenmitarbeiter)

Die App für Fahrer und Packer, als Flutter-Projekt für iPhone und Android.
Sie zeigt dieselben Abläufe wie der Klick-Prototyp in `../prototype`:

- Anmelden mit Mitarbeiter-ID und Passwort (das Konto legt der Ladenbesitzer im Dashboard an)
- Bestellungen sehen: Neu, Aktiv, Erledigt
- Bestellung bestätigen oder an den Laden zurückgeben
- Packen mit Checkliste, fehlende Artikel ersetzen oder streichen
- Lieferung starten, Standort teilen, ankommen, Übergabe festhalten
- Problem melden, Rückmeldung an den Laden geben
- Chat mit Kunde und Laden, Anruf-Ansicht
- Profil mit den Schaltern für neue Bestellungen, Standort und Anrufe

## Stand

Nur Oberfläche mit Beispieldaten. Nichts wird gespeichert oder gesendet.
Die Stellen, an denen später der Server oder das Telefon angesprochen wird,
sind im Code mit „Stand-in“ markiert (`lib/team.dart`).

Noch nicht enthalten: echte Anmeldung, echte Bestellungen, echter Standort
(GPS), echte Karte, echte Anrufe, Push-Nachrichten.

## Aufbau

| Datei | Inhalt |
|---|---|
| `lib/main.dart` | Start der App, Anruf und kurze Bestätigungen über allen Screens |
| `lib/team.dart` | Zustand und alle Aktionen (Bestellungen, Chat, Anruf) |
| `lib/data.dart` | Bestellung, Status, Chat-Nachricht, Beispieldaten |
| `lib/catalog.dart` | Produktliste, dieselbe wie in der Kunden-App |
| `lib/theme.dart` | Farben, Schrift, gemeinsame Bausteine |
| `lib/screens/` | Anmeldung, die drei Tabs, Bestellung, Chat, Anruf |
| `lib/widgets/` | Schalter, Status-Chips, Sheets, Karten-Platzhalter |
| `test/widget_test.dart` | Drei Durchläufe: packen, liefern, chatten |

## Bauen

Der Build läuft automatisch auf GitHub (`.github/workflows/build-apps.yml`).
Die fertige Android-Testdatei liegt auf der Release-Seite „Test builds“ des
Repositorys. Lokal auf Windows: Flutter installieren, dann in diesem Ordner
`flutter run`.
