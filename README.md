# Event Sport — guide TV

Fichier `tv_guide.json` utilisé par l'app **Event Sport** : pour chaque match
de football des prochains jours, les chaînes françaises qui le diffusent.

- **Adresse :** https://majramz.github.io/eventsport-tvguide/tv_guide.json
- **Mise à jour :** automatique, chaque nuit (GitHub Actions).
- **Sources :** matchs via l'API publique d'ESPN, programmes TV via
  [XML TV Fr](https://xmltvfr.fr) (guide téléchargé une seule fois par mise à
  jour, par respect pour ce service gratuit).
- **Second guide :** programmes de canalplus.com (3 jours, chaînes de sport
  seulement), récupérés par l'outil libre [iptv-org/epg](https://github.com/iptv-org/epg)
  et croisés avec le premier (règle dans `lib/cross.dart`). S'il échoue, le
  calcul continue avec XML TV Fr seul.

Format :

```json
{
  "generatedAt": "2026-11-08T14:37:04Z",
  "source": "xmltvfr.fr + canalplus.com",
  "channels": { "espn-401876407": ["Ligue 1+ 3"] },
  "channelsAll": { "espn-401876408": ["Canal+ Foot", "Canal+ Live 2", "DAZN 1", "beIN SPORTS 1"] },
  "matches": { "espn-401876407": { "league": "fra.1", "start": "…", "home": "…", "away": "…" } }
}
```

`channels` : 3 chaînes au plus par match, la plus probable en premier
(lu par toutes les versions de l'app). `channelsAll` : la liste complète
(jusqu'à 5), seulement pour les matchs qui en ont plus de 3 (app v1.1 et
suivantes).

Lancer à la main : `dart run bin/build_tv_guide.dart [--second-guide canalplus.xml] [--debug marseille]`
