import 'package:eventsport_tvguide/matcher.dart';
import 'package:test/test.dart';

void main() {
  final kickoff = DateTime.utc(2026, 11, 8, 14);
  TvProgramme prog(String channel, String title, String sub,
          {int offsetMin = -30, String desc = ''}) =>
      TvProgramme(
        channel: channel,
        startUtc: kickoff.add(Duration(minutes: offsetMin)),
        title: title,
        subTitle: sub,
        description: desc,
      );

  test('chaîne dédiée trouvée, programmes hors horaire ignorés', () {
    final result = matchFixturesToChannels(
      [
        FixtureRef(id: 'm1', kickoffUtc: kickoff, home: 'Rennes', away: 'Lille')
      ],
      [
        prog('Ligue 1+ 3', "Football : Ligue 1 McDonald's", 'Rennes / Lille'),
        prog('Ligue 1+', 'Rennes / Lille', 'Rediffusion',
            offsetMin: -600), // la nuit
        prog('La chaîne du Père Noël', 'Rennes / Lille',
            ''), // pas une chaîne de sport
      ],
    );
    expect(result['m1'], ['Ligue 1+ 3']);
  });

  test('noms traduits : Napoli → Naples, Barcelona → Barcelone', () {
    final result = matchFixturesToChannels(
      [
        FixtureRef(id: 'n', kickoffUtc: kickoff, home: 'Napoli', away: 'Lazio'),
        FixtureRef(
            id: 'b', kickoffUtc: kickoff, home: 'Atlético', away: 'Barcelona'),
      ],
      [
        prog('DAZN 1', 'Naples / Lazio Rome', 'Football. Serie A 11e journée.'),
        prog('DAZN 2', 'Atlético Madrid / FC Barcelone', 'Football. Liga.'),
      ],
    );
    expect(result['n'], ['DAZN 1']);
    expect(result['b'], ['DAZN 2']);
  });

  test('derby : Man Utd n’est pas confondu avec Man City', () {
    final result = matchFixturesToChannels(
      [
        FixtureRef(
            id: 'd', kickoffUtc: kickoff, home: 'Man Utd', away: 'Aston Villa')
      ],
      [
        prog('Canal+ Foot', 'Football : Premier League',
            'Manchester City / Aston Villa')
      ],
    );
    expect(result.containsKey('d'), isFalse);
  });

  test('la chaîne dédiée passe avant le multiplex', () {
    final fixtures = [
      FixtureRef(
          id: 'a', kickoffUtc: kickoff, home: 'Brighton', away: 'Brentford'),
      FixtureRef(
          id: 'c', kickoffUtc: kickoff, home: 'C Palace', away: 'Liverpool'),
    ];
    final result = matchFixturesToChannels(fixtures, [
      prog('Canal+ Foot', 'Multiplex Premier League', '',
          desc: 'Brighton / Brentford, Crystal Palace / Liverpool'),
      prog(
          'Canal+ Live 5', 'Football : Premier League', 'Brighton / Brentford'),
    ]);
    expect(result['a'], ['Canal+ Live 5', 'Canal+ Foot']);
  });

  test('normalisation des accents', () {
    expect(normalize('Atlético de Madrid / Séville'),
        'atletico de madrid seville');
  });

  test('sélections : noms anglais (ESPN) ↔ français (guide TV)', () {
    final result = matchFixturesToChannels(
      [
        FixtureRef(
            id: 'it', kickoffUtc: kickoff, home: 'Italy', away: 'France'),
        FixtureRef(
            id: 'tr', kickoffUtc: kickoff, home: 'Türkiye', away: 'Czechia'),
      ],
      [
        prog('TF1', 'Football : Ligue des nations', 'Italie / France'),
        prog('beIN SPORTS 1', 'Turquie / Tchéquie', 'Ligue des nations'),
      ],
    );
    expect(result['it'], ['TF1']);
    expect(result['tr'], ['beIN SPORTS 1']);
  });

  test('sélections africaines : Congo DR → RD Congo, Cape Verde → Cap-Vert',
      () {
    final result = matchFixturesToChannels(
      [
        FixtureRef(
            id: 'cv', kickoffUtc: kickoff, home: 'Congo DR', away: 'Cape Verde'),
      ],
      [
        prog('beIN SPORTS 2', 'Football : Qualifications CAN',
            'RD Congo / Cap-Vert'),
      ],
    );
    expect(result['cv'], ['beIN SPORTS 2']);
  });

  test('chaînes avec accents reconnues, chaînes étrangères ignorées', () {
    final result = matchFixturesToChannels(
      [
        FixtureRef(
            id: 'e', kickoffUtc: kickoff, home: 'England', away: 'Croatia')
      ],
      [
        prog('La chaîne l’Équipe', 'Football : Ligue des nations',
            'Angleterre / Croatie'),
        prog('RTL TVI', 'Angleterre / Croatie', ''),
      ],
    );
    expect(result['e'], ['La chaîne l’Équipe']);
  });

  test('noms ESPN officiels longs : Maghreb As De Fès ↔ « Maghreb Fez »', () {
    final result = matchFixturesToChannels(
      [
        FixtureRef(
            id: 'caf',
            kickoffUtc: kickoff,
            home: 'Pyramids FC',
            away: 'Maghreb As De Fès'),
        FixtureRef(
            id: 'sfax',
            kickoffUtc: kickoff,
            home: 'Club Sportif Sfaxien',
            away: 'AS Maniema Union'),
      ],
      [
        prog('beIN SPORTS MAX 10', 'Football : Ligue des champions de la CAF',
            'Pyramids / Maghreb Fez'),
        prog('beIN SPORTS MAX 8', 'Football : Coupe de la CAF',
            'CS Sfaxien / Maniema'),
      ],
    );
    expect(result['caf'], ['beIN SPORTS MAX 10']);
    expect(result['sfax'], ['beIN SPORTS MAX 8']);
  });

  test('recherche de secours ambiguë (2 matchs possibles) : ignorée', () {
    final result = matchFixturesToChannels(
      [
        FixtureRef(
            id: 'a',
            kickoffUtc: kickoff,
            home: 'Petro de Luanda',
            away: 'Horoya Athletic'),
        FixtureRef(
            id: 'b',
            kickoffUtc: kickoff,
            home: 'Sagrada Luanda',
            away: 'Horoya Conakry'),
      ],
      [prog('beIN SPORTS MAX 9', 'Football', 'Luanda / Horoya')],
    );
    expect(result, isEmpty);
  });

  test('avant-match inclus : programme 60 min avant le coup d’envoi trouvé', () {
    // Cas réel Toulouse – PSG (4/12) : Ligue 1+ et Ligue 1+ 2 à −60 min,
    // DAZN 1 à −15 min. Les trois chaînes doivent sortir.
    final result = matchFixturesToChannels(
      [
        FixtureRef(
            id: 'tfc',
            kickoffUtc: kickoff,
            home: 'Toulouse',
            away: 'Paris Saint-Germain')
      ],
      [
        prog('Ligue 1+', "Football : Ligue 1 McDonald's", 'Toulouse / Paris-SG',
            offsetMin: -60),
        prog('Ligue 1+ 2', "Football : Ligue 1 McDonald's",
            'Toulouse / Paris-SG',
            offsetMin: -60),
        prog('DAZN 1', 'Toulouse / Paris-SG', 'Football. Ligue 1',
            offsetMin: -15),
        // Trop tôt pour être ce match.
        prog('beIN SPORTS 1', 'Toulouse / Paris-SG', 'Rediffusion',
            offsetMin: -180),
      ],
    );
    expect(result['tfc'], unorderedEquals(['Ligue 1+', 'Ligue 1+ 2', 'DAZN 1']));
  });

  test('émission autour du match (L’Équipe « Spéciale ») : pas une diffusion',
      () {
    // Cas réel Aston Villa – PSG (8/12).
    final result = matchFixturesToChannels(
      [
        FixtureRef(
            id: 'avl',
            kickoffUtc: kickoff,
            home: 'Aston Villa',
            away: 'Paris Saint-Germain'),
        FixtureRef(
            id: 'bru', kickoffUtc: kickoff, home: 'Naples', away: 'Club Bruges'),
      ],
      [
        prog('La chaine l’Équipe', 'La grande soirée Ligue des Champions',
            'Spéciale Aston Villa - Paris-SG',
            offsetMin: -2),
        prog('Canal+ Sport', 'Plateau avant-match UEFA Champions League',
            'Aston Villa - Paris-SG',
            offsetMin: -10),
        prog('Canal+ Foot', 'Football : Ligue des champions',
            'Aston Villa / Paris-SG',
            offsetMin: -5),
        prog('Canal+ Live 1', 'Aston Villa / Paris-SG',
            'Ligue des champions - 6e journée',
            offsetMin: -5),
        // « Club » dans un nom d'équipe : pas une émission.
        prog('Canal+ Live 7', 'Naples / Club Bruges',
            'Ligue des champions - 6e journée',
            offsetMin: -5),
      ],
    );
    expect(result['avl'], unorderedEquals(['Canal+ Foot', 'Canal+ Live 1']));
    expect(result['bru'], ['Canal+ Live 7']);
  });

  test('chaînes de sport : Canal+ sport oui, Canal J et régionales non', () {
    for (final c in [
      'Canal+',
      'Canal+ Foot',
      'Canal+ Sport',
      'Canal+ Sport 360',
      'Canal+ Live 8',
      'Canal+ Premier League',
      'Ligue 1+ 2',
      'beIN SPORTS MAX 10',
      'France 2',
      'La chaine l’Équipe',
    ]) {
      expect(isSportChannel(c), isTrue, reason: c);
    }
    for (final c in [
      'CANAL J',
      'Canal+ Kids',
      'Canal+ Cinema',
      'Canal 21',
      'France 3 - Alpes',
      'France 24',
      'RMC Découverte',
    ]) {
      expect(isSportChannel(c), isFalse, reason: c);
    }
  });
}
