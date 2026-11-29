// Tests du croisement des guides TV (lib/cross.dart), point par point.
// Match fictif : Lens – Nantes, coup d'envoi à 20 h UTC.
import 'package:eventsport_tvguide/cross.dart';
import 'package:eventsport_tvguide/matcher.dart';
import 'package:test/test.dart';

void main() {
  final kickoff = DateTime.utc(2026, 12, 5, 20);
  final match = FixtureRef(
      id: 'm', kickoffUtc: kickoff, home: 'Lens', away: 'Nantes');

  /// Un programme sur [channel], [offsetMin] minutes après le coup d'envoi.
  TvProgramme prog(String channel, {int offsetMin = 0, String title = ''}) =>
      TvProgramme(
          channel: channel,
          startUtc: kickoff.add(Duration(minutes: offsetMin)),
          title: title);

  /// Un guide qui a trouvé le match sur [found] (vide : pas trouvé), et qui
  /// montre aussi [others] (programmes sans rapport, même heure ou non).
  GuideResult guide(String name, List<String> found,
          {List<TvProgramme> others = const [], bool canal = false}) =>
      GuideResult(
        name,
        channels: found.isEmpty ? {} : {'m': found},
        programmes: [for (final c in found) prog(c), ...others, prog('TF1', offsetMin: -600)],
        authoritative: canal ? canalAuthority : (_) => false,
      );

  List<String>? cross(List<GuideResult> guides) =>
      crossGuides([match], guides)['m'];

  group('1. Reconnaître une même chaîne dans des guides différents', () {
    test('majuscules, « + », apostrophes et accents ignorés', () {
      expect(channelKey('CANAL+LIVE 2'), channelKey('Canal+ Live 2'));
      expect(channelKey("L'EQUIPE"), channelKey('La chaîne L’Équipe'));
      expect(channelKey('BEIN SPORTS 1'), channelKey('beIN Sports 1'));
      expect(channelKey('CANAL+SPORT360'), channelKey('Canal+ Sport 360'));
    });

    test('des chaînes proches restent distinctes', () {
      expect(channelKey('Canal+ Sport'), isNot(channelKey('Canal+ Sport 360')));
      expect(channelKey('DAZN 1'), isNot(channelKey('DAZN 10')));
      expect(channelKey('Ligue 1+ 3'), isNot(channelKey('Ligue 1+ 13')));
    });
  });

  group('2. Jamais deux fois la même chaîne', () {
    test('même chaîne écrite différemment par 3 guides → une seule fois', () {
      expect(
        cross([
          guide('xmltvfr.fr', ['beIN SPORTS 1']),
          guide('canalplus.com', ['BEIN SPORTS 1']),
          guide('programme-tv.net', ['beIN Sports 1']),
        ]),
        ['beIN SPORTS 1'], // nom du guide principal
      );
    });

    test('« Canal+ » et « Canal+ Live 2 » : deux chaînes, la précise d’abord',
        () {
      expect(
        cross([
          guide('xmltvfr.fr', ['Canal+']),
          guide('canalplus.com', ['Canal+ Live 2'], canal: true),
        ]),
        ['Canal+ Live 2', 'Canal+'],
      );
      expect(cross([guide('xmltvfr.fr', ['Canal+', 'Canal+ Live 2'])]),
          ['Canal+ Live 2', 'Canal+']);
      // Ligue 1+ : la principale d'abord, puis par numéro (choix de Ramzi,
      // 29/11/2026 ; cas Angers – Lens et Lyon – Monaco).
      expect(cross([guide('xmltvfr.fr', ['Ligue 1+', 'Ligue 1+ 2'])]),
          ['Ligue 1+', 'Ligue 1+ 2']);
      expect(
          cross([
            guide('xmltvfr.fr', ['Ligue 1+ 10', 'Ligue 1+ 2', 'Ligue 1+']),
            guide('programme-tv.net', ['Ligue 1+ 10']),
          ]),
          ['Ligue 1+', 'Ligue 1+ 2', 'Ligue 1+ 10']);
      // Autre chaîne citée par plus de guides : elle garde sa place.
      expect(
          cross([
            guide('xmltvfr.fr', ['DAZN 1', 'Ligue 1+ 3', 'Ligue 1+']),
            guide('programme-tv.net', ['DAZN 1']),
          ]),
          ['DAZN 1', 'Ligue 1+', 'Ligue 1+ 3']);
      // Canal+ Foot et Canal+ Live 2 : deux chaînes, ordre du guide.
      expect(cross([guide('xmltvfr.fr', ['Canal+ Foot', 'Canal+ Live 2'])]),
          ['Canal+ Foot', 'Canal+ Live 2']);
      // « Canal+ HD » = « Canal+ ».
      expect(
        cross([
          guide('xmltvfr.fr', ['Canal+ HD']),
          guide('canalplus.com', ['Canal+'], canal: true),
        ]),
        ['Canal+ HD'],
      );
    });

    test('nom vague « beIN SPORTS » fusionné dans « beIN SPORTS 1 »', () {
      expect(
        cross([
          guide('xmltvfr.fr', ['beIN SPORTS']),
          guide('canalplus.com', ['BEIN SPORTS 1']),
        ]),
        ['BEIN SPORTS 1'],
      );
    });

    test('« beIN SPORTS 1 HD » = « beIN SPORTS 1 » : une seule fois', () {
      expect(channelKey('beIN SPORTS 1 HD'), channelKey('beIN SPORTS 1'));
      expect(
        cross([
          guide('xmltvfr.fr', ['beIN SPORTS 1 HD']),
          guide('canalplus.com', ['BEIN SPORTS 1']),
        ]),
        ['beIN SPORTS 1 HD'],
      );
    });

    test('beIN SPORTS 1 et beIN SPORTS MAX 8 : deux chaînes, les deux', () {
      expect(
        cross([
          guide('xmltvfr.fr', ['beIN SPORTS 1 HD', 'beIN SPORTS MAX 8']),
          guide('canalplus.com', ['BEIN SPORTS 1']),
        ]),
        ['beIN SPORTS 1 HD', 'beIN SPORTS MAX 8'],
      );
      // Même sans numéro, « beIN SPORTS » n'absorbe pas une MAX.
      expect(
        cross([guide('xmltvfr.fr', ['beIN SPORTS', 'beIN SPORTS MAX 8'])]),
        ['beIN SPORTS', 'beIN SPORTS MAX 8'],
      );
    });

    test('« Canal+ Sport » et « Canal+ Sport 360 » : deux chaînes, gardées', () {
      expect(
        cross([guide('xmltvfr.fr', ['Canal+ Sport', 'Canal+ Sport 360'])]),
        ['Canal+ Sport', 'Canal+ Sport 360'],
      );
    });
  });

  group('3. Vote : la chaîne citée par le plus de guides en premier', () {
    test('2 guides sur 3 d’accord passent avant le 3e', () {
      expect(
        cross([
          guide('xmltvfr.fr', ['DAZN 1']),
          guide('canalplus.com', ['beIN SPORTS 2']),
          guide('programme-tv.net', ['beIN SPORTS 2']),
        ]),
        ['beIN SPORTS 2', 'DAZN 1'],
      );
    });

    test('à égalité, l’ordre du guide principal', () {
      expect(
        cross([
          guide('xmltvfr.fr', ['Ligue 1+ 2']),
          guide('canalplus.com', ['Eurosport 1']),
        ]),
        ['Ligue 1+ 2', 'Eurosport 1'],
      );
    });

    test('au plus 5 chaînes, dans l’ordre', () {
      expect(
        cross([
          guide('xmltvfr.fr', ['TF1', 'M6', 'W9', 'TMC', 'France 2', 'France 3'])
        ]),
        ['TF1', 'M6', 'W9', 'TMC', 'France 2'],
      );
    });
  });

  group('4. Contradictions : une chaîne démentie est retirée', () {
    test('canalplus.com fait foi pour Canal+ : autre programme → retirée', () {
      expect(
        cross([
          guide('xmltvfr.fr', ['Canal+', 'beIN SPORTS 1']),
          guide('canalplus.com', [],
              others: [prog('Canal+', offsetMin: -5, title: 'Rugby')],
              canal: true),
        ]),
        ['beIN SPORTS 1'],
      );
    });

    test('canalplus.com ne fait pas foi pour beIN : 1 contre 1 → gardée', () {
      expect(
        cross([
          guide('xmltvfr.fr', ['beIN SPORTS 1']),
          guide('canalplus.com', [],
              others: [prog('BEIN SPORTS 1', title: 'Tennis')], canal: true),
        ]),
        ['beIN SPORTS 1'],
      );
    });

    test('2 guides démentent, 1 seul cite → retirée', () {
      expect(
        cross([
          guide('xmltvfr.fr', ['beIN SPORTS 1']),
          guide('canalplus.com', [],
              others: [prog('BEIN SPORTS 1', title: 'Tennis')]),
          guide('programme-tv.net', [],
              others: [prog('beIN Sports 1', offsetMin: 5, title: 'Tennis')]),
        ]),
        isNull,
      );
    });

    test('programme loin du coup d’envoi : pas une contradiction', () {
      expect(
        cross([
          guide('xmltvfr.fr', ['Canal+']),
          guide('canalplus.com', [],
              others: [prog('Canal+', offsetMin: -120)], canal: true),
        ]),
        ['Canal+'],
      );
    });
  });

  group('5. Table des droits seulement en dernier recours', () {
    test('trouvé par un seul guide → gardé', () {
      expect(
        cross([
          guide('xmltvfr.fr', []),
          guide('canalplus.com', ['Canal+ Foot'], canal: true),
          guide('programme-tv.net', []),
        ]),
        ['Canal+ Foot'],
      );
    });

    test('aucun guide ne trouve le match → absent (table des droits)', () {
      expect(
        cross([guide('xmltvfr.fr', []), guide('canalplus.com', [])]),
        isNull,
      );
    });

    test('guide indisponible (aucun programme) : ignoré', () {
      expect(
        cross([
          guide('xmltvfr.fr', ['DAZN 1']),
          GuideResult('canalplus.com', channels: {}, programmes: []),
        ]),
        ['DAZN 1'],
      );
    });
  });

  group('6. Liste des chaînes demandées à iptv-org/epg', () {
    test('noms propres, chaînes hors sport ignorées', () {
      expect(prettyChannel('CANAL+LIVE 12'), 'Canal+ Live 12');
      expect(prettyChannel('CANAL+FOOT'), 'Canal+ Foot');
      expect(prettyChannel('BEIN SPORTS 1'), 'beIN SPORTS 1');
      expect(prettyChannel('LIGUE 1+ 3'), 'Ligue 1+ 3');
      expect(prettyChannel("L'EQUIPE"), 'La chaîne L’Équipe');
      expect(prettyChannel('TF1'), 'TF1');
      expect(prettyChannel('CANAL+ KIDS'), isNull);
      expect(prettyChannel('FRANCE 3 ALPES'), isNull);
    });

    test('chaque chaîne une seule fois, celle qui a un xmltv_id', () {
      const official = '''
<?xml version="1.0" encoding="UTF-8"?>
<channels>
  <channel site="canalplus.com" lang="fr" xmltv_id="" site_id="#1045">CANAL+FOOT</channel>
  <channel site="canalplus.com" lang="fr" xmltv_id="CanalPlusFoot.fr@SD" site_id="#19">CANAL+FOOT</channel>
  <channel site="canalplus.com" lang="fr" xmltv_id="" site_id="#1136">CANAL+LIVE 2</channel>
  <channel site="canalplus.com" lang="fr" xmltv_id="LEquipe.fr@SD" site_id="#451">L&apos;EQUIPE</channel>
  <channel site="canalplus.com" lang="fr" xmltv_id="" site_id="#999">CANAL+ KIDS</channel>
</channels>''';
      final out = sportChannelsXml(official);
      expect(out.count, 3);
      expect(out.xml, contains('site_id="#19"'));
      expect(out.xml, isNot(contains('#1045')));
      expect(out.xml, contains('xmltv_id="ES.canallive2"'));
      expect(out.xml, contains('>Canal+ Live 2</channel>'));
      expect(out.xml, contains('>La chaîne L’Équipe</channel>'));
      expect(out.xml, isNot(contains('KIDS')));
    });
  });
}
