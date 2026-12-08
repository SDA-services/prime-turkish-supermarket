# Shops (White Label)

Ein Code für alle Kunden. Was sich von Shop zu Shop unterscheidet, steht in
**einer Datei pro Shop**: `shops/<shop-id>/shop.json`.

| Feld | Bedeutung |
|---|---|
| `id` | Kurzname des Shops, gleich dem Ordnernamen (z. B. `prime`) |
| `name`, `shortName` | Name in Apps und Dashboard |
| `orderPrefix` | Vorsilbe der Bestellnummern, z. B. `PT` → PT-2001 |
| `country`, `currency`, `utcOffsetHours` | Land (für Google Pay), Währung, Zeitzone (Dubai: 4) |
| `store` | Adresse, Telefon und Position (lat/lng) des Ladens |
| `delivery` | Lieferradius in km, Liefergebühr und „gratis ab" (in Fils/Cent), versprochene Minuten |
| `brand` | Farben der Marke (Hauptfarbe, Akzent, Hintergrund …) |
| `apps` | App-Namen und App-IDs für Kunden-App und Team-App, Apple-Pay-Merchant-ID |

**Schlüssel und Passwörter gehören nie in diese Datei.** Sie kommen als
Secrets auf GitHub oder in `backend/.dev.vars` auf dem eigenen PC.

## Neuen Kunden anlegen

```bash
node tools/shop.mjs new prime "Prime Turkish Supermarket"
```

Dann in `shops/prime/shop.json` Adresse, Position (in Google Maps rechte
Maustaste auf den Laden → Koordinaten kopieren), Farben und Lieferregeln
eintragen. Prüfen:

```bash
node tools/shop.mjs check
```

Die App-IDs (`androidId`, `iosId`) sind nach dem ersten Store-Upload
endgültig. Vorher festlegen.

## Vorführen auf dem eigenen PC

```bash
cd backend
npm install          # einmal
npm run demo -- prime
```

Startet Server und Dashboard für diesen Shop, legt beim ersten Mal den
Inhaber-Login, zwei Fahrer und Beispielbestellungen an und schreibt alle
Logins in `demo-logins.txt`. Das Fenster zeigt die Adresse für Handys im
selben WLAN (z. B. `http://192.168.1.20:8787`).

In den Android-Testapps diese Adresse eintragen:
- Kunden-App: lange auf den Shop-Namen im ersten Bildschirm drücken
- Team-App: Link unter dem Login

## Für einen Kunden veröffentlichen

1. Auf GitHub die Variable `SHOP` auf die Shop-ID setzen (Settings →
   Secrets and variables → Actions → Variables).
2. Der Workflow „Server" legt einen eigenen Server und eine eigene
   Datenbank für diesen Shop an (`<id>-api`, `<id>-db`).
3. Der Workflow „Build apps" baut Kunden-App und Team-App mit Name,
   Farben und App-IDs dieses Shops.
4. Stripe: das Stripe-Konto **des Kunden** (eigene Schlüssel als Secrets).
   Das Geld geht direkt an den Laden.

Für mehrere Shops gleichzeitig: pro Shop ein eigenes Repository (Kopie)
oder pro Shop eigene Variablen-Sätze. Der Code bleibt derselbe.

## Google Maps

Drei Schlüssel, alle im Google-Cloud-Projekt des Shops:

| Schlüssel | Wo eintragen | Wofür | Einschränken auf |
|---|---|---|---|
| App-Schlüssel | Secret `GOOGLE_MAPS_API_KEY` | Karten in Kunden- und Team-App | Android-Apps (App-ID + SHA-1) und iOS-Apps (Bundle-ID); Maps SDK for Android/iOS |
| Browser-Schlüssel | Variable `GOOGLE_MAPS_BROWSER_KEY` | Karte im Dashboard | Website-Adresse des Dashboards; Maps JavaScript API |
| Server-Schlüssel | Secret `GOOGLE_MAPS_SERVER_KEY` | Adresssuche (Straße zum Pin, Suche) | Geocoding API |

Ohne Schlüssel funktioniert alles weiter: Die Apps zeigen eine gezeichnete
Karte, das Dashboard nutzt OpenStreetMap, und die Adresse wird eingetippt.
Für die Vorführung auf dem PC trägst du die Schlüssel in `backend/.dev.vars`
ein (`GOOGLE_MAPS_SERVER_KEY=…`, `GOOGLE_MAPS_BROWSER_KEY=…`).

## Was der Kunde individuell bekommt

Name, Farben, Währung, Liefergebiet, App-Namen und App-IDs kommen aus
`shop.json`. Logo, App-Icon, Bilder und eigene Bildschirm-Designs werden pro
Kunde von Hand angepasst (Ordner `assets/` der Apps).
