// Croisement de plusieurs guides TV : xmltvfr.fr (principal), canalplus.com
// et programme-tv.net (récupérés avec l'outil libre iptv-org/epg).
// La règle de vote est décrite sur [crossGuides]. La table des droits de
// l'app ne sert qu'en dernier recours, quand aucun guide ne trouve le match.
import 'package:xml/xml.dart';

import 'matcher.dart';

/// Filtre la liste de chaînes d'iptv-org/epg (format `*.channels.xml`) :
/// seulement nos chaînes de sport, une fois chacune (de préférence l'entrée
/// qui a un `xmltv_id`), renommées avec [prettyChannel]. L'identifiant
/// `xmltv_id` est remplacé par le nôtre (« ES.canallive2 ») : beaucoup
/// d'entrées n'en ont pas, et le guide produit relie ses programmes par lui.
({String xml, int count}) sportChannelsXml(String channelsXml) {
  final doc = XmlDocument.parse(channelsXml);
  final picked = <String, XmlElement>{};
  for (final ch in doc.findAllElements('channel')) {
    final name = prettyChannel(ch.innerText.trim());
    if (name == null) continue;
    final key = channelKey(name);
    final hasId = (ch.getAttribute('xmltv_id') ?? '').isNotEmpty;
    final previous = picked[key];
    if (previous == null ||
        (hasId && (previous.getAttribute('xmltv_id') ?? '').isEmpty)) {
      picked[key] = ch;
    }
  }
  final b = XmlBuilder()..processing('xml', 'version="1.0" encoding="UTF-8"');
  b.element('channels', nest: () {
    for (final entry in picked.entries) {
      final ch = entry.value;
      b.element('channel', attributes: {
        'site': ch.getAttribute('site') ?? '',
        'lang': ch.getAttribute('lang') ?? 'fr',
        'xmltv_id': 'ES.${entry.key}',
        'site_id': ch.getAttribute('site_id') ?? '',
      }, nest: prettyChannel(ch.innerText.trim()));
    }
  });
  return (
    xml: b.buildDocument().toXmlString(pretty: true),
    count: picked.length
  );
}

/// Clé de comparaison d'une chaîne entre les deux guides :
/// « CANAL+LIVE 2 » et « Canal+ Live 2 » → « canallive2 »,
/// « La chaîne L'Équipe » et « L'EQUIPE » → « lequipe ».
/// La qualité d'image ne change pas la chaîne : « beIN SPORTS 1 HD » =
/// « beIN SPORTS 1 ».
String channelKey(String name) => normalize(name)
    .replaceFirst(RegExp(r'^la chaine '), '')
    .replaceFirst(RegExp(r' (hd|sd|uhd|4k)$'), '')
    .replaceAll(' ', '');

bool _isCanal(String key) => key.startsWith('canal');

/// [specific] est une variante plus précise de [generic] (« canallive2 » de
/// « canal », « ligue13 » de « ligue1 », « beinsports1 » de « beinsports »).
/// Noms vagues, sans numéro, qui ne sont pas une vraie chaîne : fusionnés
/// dans la variante précise (« beIN SPORTS » → « beIN SPORTS 1 »).
/// « Canal+ » et « Ligue 1+ » sont de vraies chaînes : jamais fusionnées,
/// affichées à côté de « Canal+ Live 2 » ou « Ligue 1+ 2 » (voir [_family]).
/// « Canal+ Sport » n'est pas non plus une version de « Canal+ Sport 360 ».
const _vague = {
  'beinsports',
  'beinsportsmax',
  'dazn',
  'eurosport',
  'rmcsport',
};

/// Familles où la chaîne précise passe avant la principale à l'affichage.
/// Pas « Ligue 1+ » : voir [_numericFamilies].
const _family = {..._vague, 'canal'};

/// Familles affichées dans l'ordre : la chaîne principale, puis ses canaux
/// numérotés par numéro croissant (« Ligue 1+ », « Ligue 1+ 2 »,
/// « Ligue 1+ 10 »), quel que soit leur nombre de voix. Choix de Ramzi le
/// 29/11/2026 (cas Lyon – Monaco).
const _numericFamilies = {'ligue1'};

/// Remet les chaînes de chaque famille de [_numericFamilies] dans l'ordre,
/// à la place de la première d'entre elles (les autres chaînes ne bougent
/// pas).
void _orderNumericFamilies(List<_Candidate> kept) {
  for (final main in _numericFamilies) {
    bool inFamily(_Candidate c) =>
        c.key == main ||
        (_startsFamily(c.key, main) &&
            int.tryParse(c.key.substring(main.length)) != null);
    final at = kept.indexWhere(inFamily);
    if (at < 0) continue;
    int number(_Candidate c) =>
        c.key == main ? 0 : int.parse(c.key.substring(main.length));
    final members = kept.where(inFamily).toList()
      ..sort((a, b) => number(a) - number(b));
    kept.removeWhere(inFamily);
    kept.insertAll(at, members);
  }
}

bool _startsFamily(String specific, String generic) =>
    specific != generic &&
    specific.startsWith(generic) &&
    // « beinsportsmax7 » n'est pas une variante de « beinsports ».
    !(generic == 'beinsports' && specific.startsWith('beinsportsmax'));

/// [specific] remplace [generic] (nom vague) : fusion.
bool _refines(String specific, String generic) =>
    _vague.contains(generic) && _startsFamily(specific, generic);

/// [specific] est une chaîne précise de la famille de [generic] : affichée
/// avant elle.
bool _moreSpecific(String specific, String generic) =>
    _family.contains(generic) && _startsFamily(specific, generic);

/// Nom propre d'une chaîne du second guide (canalplus.com écrit en
/// majuscules : « CANAL+LIVE 2 »), ou `null` si on ne la suit pas.
String? prettyChannel(String rawName) {
  final k = channelKey(rawName);
  final rules = <RegExp, String Function(Match)>{
    RegExp(r'^canal$'): (_) => 'Canal+',
    RegExp(r'^canalfoot$'): (_) => 'Canal+ Foot',
    RegExp(r'^canalsport$'): (_) => 'Canal+ Sport',
    RegExp(r'^canalsport360$'): (_) => 'Canal+ Sport 360',
    RegExp(r'^canallive(\d+)$'): (m) => 'Canal+ Live ${m[1]}',
    RegExp(r'^canalpremierleague$'): (_) => 'Canal+ Premier League',
    RegExp(r'^beinsports([1-3])$'): (m) => 'beIN SPORTS ${m[1]}',
    RegExp(r'^beinsportsmax(\d+)$'): (m) => 'beIN SPORTS MAX ${m[1]}',
    RegExp(r'^dazn(\d+)$'): (m) => 'DAZN ${m[1]}',
    RegExp(r'^ligue1(\d*)$'): (m) => 'Ligue 1+${m[1]!.isEmpty ? '' : ' ${m[1]}'}',
    RegExp(r'^eurosport([12])$'): (m) => 'Eurosport ${m[1]}',
    RegExp(r'^lequipe$'): (_) => 'La chaîne L’Équipe',
    RegExp(r'^rmcsport([12])$'): (m) => 'RMC Sport ${m[1]}',
    RegExp(r'^(tf1|m6|w9|tmc)$'): (m) => m[1]!.toUpperCase(),
    RegExp(r'^france([2-4])$'): (m) => 'France ${m[1]}',
  };
  for (final rule in rules.entries) {
    final m = rule.key.firstMatch(k);
    if (m != null) return rule.value(m);
  }
  return null;
}

/// Ce qu'un guide TV a donné : ses correspondances match → chaînes
/// ([matchFixturesToChannels]) et ses programmes de sport.
class GuideResult {
  const GuideResult(
    this.name, {
    required this.channels,
    required this.programmes,
    this.authoritative = _never,
  });

  final String name;
  final Map<String, List<String>> channels;
  final List<TvProgramme> programmes;

  /// Le guide fait foi pour cette chaîne (clé [channelKey]) : s'il y montre
  /// un autre programme au coup d'envoi, les autres guides ont tort.
  final bool Function(String key) authoritative;
}

bool _never(String _) => false;

/// canalplus.com fait foi pour les chaînes Canal+.
bool canalAuthority(String key) => _isCanal(key);

class _Candidate {
  _Candidate(this.key, this.name, this.order);
  final String key;
  final String name;
  final int order; // guide principal d'abord, puis ordre dans le guide
  final votes = <int>{}; // index des guides qui citent la chaîne
}

/// Chaînes finales de chaque match, par vote entre [guides] (le premier est
/// le guide principal : à égalité, son ordre prime) :
/// 1. on regroupe les chaînes citées par les guides (même chaîne écrite
///    autrement, ou en HD : une seule fois) ; un nom vague sans numéro est
///    fusionné dans la variante précise (« beIN SPORTS » → « beIN SPORTS
///    1 ») ; « Canal+ » et « Ligue 1+ » restent des chaînes à part ;
/// 2. une chaîne est retirée si un guide qui fait foi pour elle y montre un
///    autre programme au coup d'envoi, ou si plus de guides la contredisent
///    (autre programme à cette heure) que de guides ne la citent ;
/// 3. les chaînes citées par le plus de guides passent en premier.
/// Un match sans chaîne restante est absent : l'app prend alors la table
/// des droits, en dernier recours.
Map<String, List<String>> crossGuides(
  List<FixtureRef> fixtures,
  List<GuideResult> guides, {
  // 5 au plus, la plus probable en premier : l'agenda de l'app n'affiche
  // que la première, la fiche de match toutes.
  int maxChannels = 5,
  Duration contradiction = const Duration(minutes: 15),
}) {
  final active = guides.where((g) => g.programmes.isNotEmpty).toList();
  // Même avec un seul guide, on passe par le regroupement : jamais deux fois
  // la même chaîne, ni « Canal+ » à côté de « Canal+ Live 2 ».
  if (active.isEmpty) return const {};

  // Par guide : chaîne (clé) → débuts de ses programmes.
  final starts = <Map<String, List<DateTime>>>[];
  for (final g in active) {
    final m = <String, List<DateTime>>{};
    for (final p in g.programmes) {
      m.putIfAbsent(channelKey(p.channel), () => []).add(p.startUtc);
    }
    starts.add(m);
  }
  bool shows(int gi, String key, DateTime kickoff) =>
      (starts[gi][key] ?? const [])
          .any((s) => s.difference(kickoff).abs() <= contradiction);

  final result = <String, List<String>>{};
  for (final f in fixtures) {
    // 1. Regroupement des chaînes citées.
    final cands = <String, _Candidate>{};
    for (var gi = 0; gi < active.length; gi++) {
      final list = active[gi].channels[f.id] ?? const <String>[];
      for (var pos = 0; pos < list.length; pos++) {
        final k = channelKey(list[pos]);
        cands
            .putIfAbsent(k, () => _Candidate(k, list[pos], gi * 100 + pos))
            .votes
            .add(gi);
      }
    }
    if (cands.isEmpty) continue;
    for (final generic in cands.values.toList()) {
      final finer =
          cands.values.where((c) => _refines(c.key, generic.key)).firstOrNull;
      if (finer == null) continue;
      finer.votes.addAll(generic.votes);
      cands.remove(generic.key);
    }

    // 2. Contradictions.
    final kept = cands.values.where((c) {
      final against = [
        for (var gi = 0; gi < active.length; gi++)
          if (!c.votes.contains(gi) && shows(gi, c.key, f.kickoffUtc)) gi,
      ];
      if (against.any((gi) => active[gi].authoritative(c.key))) return false;
      return against.length <= c.votes.length;
    }).toList();

    // 3. Classement : le plus de voix d'abord ; à égalité, la chaîne précise
    // avant la principale de sa famille (« Canal+ Live 2 » puis « Canal+ »),
    // puis l'ordre du guide principal.
    kept.sort((a, b) {
      if (a.votes.length != b.votes.length) {
        return b.votes.length - a.votes.length;
      }
      if (_moreSpecific(a.key, b.key)) return -1;
      if (_moreSpecific(b.key, a.key)) return 1;
      return a.order - b.order;
    });
    // Ligue 1+ : principale puis canaux par numéro (avant la coupe).
    _orderNumericFamilies(kept);
    // Contrôle final : une clé de chaîne n'apparaît qu'une fois.
    final seen = <String>{};
    final channels = kept
        .where((c) => seen.add(c.key))
        .take(maxChannels)
        .map((c) => c.name)
        .toList();
    if (channels.isNotEmpty) result[f.id] = channels;
  }
  return result;
}
