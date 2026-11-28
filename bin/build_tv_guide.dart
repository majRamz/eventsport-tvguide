// Construit tv_guide.json : pour chaque match de foot des prochains jours,
// les chaînes françaises qui le diffusent, d'après le guide TV gratuit
// xmltvfr.fr (téléchargé une seule fois). Lancé chaque nuit par GitHub
// Actions (.github/workflows/update.yml) ; l'app ne lit que le résultat.
//
// Guides supplémentaires facultatifs, croisés avec le premier par vote
// (voir lib/cross.dart) :
//
//   dart run bin/build_tv_guide.dart [--out public/tv_guide.json]
//       [--guide canalplus.com=canalplus.xml]
//       [--guide programme-tv.net=programme-tv.xml] [--debug marseille]
import 'dart:convert';
import 'dart:io';

import 'package:eventsport_tvguide/cross.dart';
import 'package:eventsport_tvguide/fixtures.dart';
import 'package:eventsport_tvguide/matcher.dart';
import 'package:http/http.dart' as http;
import 'package:xml/xml_events.dart';

const guideUrl = 'https://xmltvfr.fr/xmltv/xmltv_fr.xml.gz';

Future<void> main(List<String> args) async {
  final outIndex = args.indexOf('--out');
  final out = outIndex >= 0 ? args[outIndex + 1] : 'public/tv_guide.json';
  final now = DateTime.now().toUtc();

  stdout.writeln('1/3 Matchs (ESPN)…');
  final List<FixtureRef> fixtures;
  try {
    fixtures = await fetchFixtures(now.subtract(const Duration(days: 1)),
        now.add(const Duration(days: 6)));
  } on EspnUnavailableException catch (e) {
    // Échec volontaire : le workflow ne déploie pas, l'ancien guide reste.
    stderr.writeln('$e → tv_guide.json non modifié');
    exit(1);
  }
  stdout.writeln('    ${fixtures.length} matchs');

  stdout.writeln('2/3 Guide TV ($guideUrl)…');
  final res = await http
      .get(Uri.parse(guideUrl), headers: {'User-Agent': 'EventSport/1.0'});
  if (res.statusCode != 200) {
    stderr.writeln('Guide TV indisponible (HTTP ${res.statusCode})');
    exit(1);
  }
  final xmlText = utf8.decode(gzip.decode(res.bodyBytes), allowMalformed: true);
  final programmes =
      _parseProgrammes(xmlText, from: now.subtract(const Duration(days: 1)));
  stdout.writeln('    ${programmes.length} programmes de sport retenus');

  // Guides supplémentaires (canalplus.com, programme-tv.net : produits par
  // iptv-org/epg dans le workflow), facultatifs. Absent ou illisible →
  // ignoré, le calcul continue avec les autres.
  final guides = [
    (name: 'xmltvfr.fr', programmes: programmes),
  ];
  for (var i = 0; i < args.length - 1; i++) {
    if (args[i] != '--guide') continue;
    final sep = args[i + 1].indexOf('=');
    if (sep <= 0) continue;
    final name = args[i + 1].substring(0, sep);
    final file = File(args[i + 1].substring(sep + 1));
    try {
      final bytes = file.readAsBytesSync();
      final gz = bytes.length > 1 && bytes[0] == 0x1f && bytes[1] == 0x8b;
      final progs = _parseProgrammes(
          utf8.decode(gz ? gzip.decode(bytes) : bytes, allowMalformed: true),
          from: now.subtract(const Duration(days: 1)));
      stdout.writeln('    + $name : ${progs.length} programmes de sport');
      guides.add((name: name, programmes: progs));
    } catch (e) {
      stdout.writeln('    ⚠ $name illisible ($e) : ignoré');
    }
  }

  stdout.writeln('3/3 Correspondances…');
  final results = [
    for (final g in guides)
      GuideResult(
        g.name,
        channels: matchFixturesToChannels(fixtures, g.programmes),
        programmes: g.programmes,
        authoritative:
            g.name == 'canalplus.com' ? canalAuthority : (_) => false,
      ),
  ];
  final channels = crossGuides(fixtures, results);
  for (final r in results) {
    stdout.writeln('    ${r.name.padRight(16)} ${r.channels.length} matchs trouvés');
  }
  stdout.writeln('    → après croisement : ${channels.length}/${fixtures.length} '
      'matchs avec leur chaîne (les autres : table des droits)');
  // Où restent les matchs sans chaîne : pour savoir où gagner en précision.
  final missing = <String, int>{}, total = <String, int>{};
  for (final f in fixtures) {
    total[f.league] = (total[f.league] ?? 0) + 1;
    if (!channels.containsKey(f.id)) {
      missing[f.league] = (missing[f.league] ?? 0) + 1;
    }
  }
  for (final league in total.keys) {
    stdout.writeln('      ${league.padRight(18)} sans chaîne : '
        '${missing[league] ?? 0}/${total[league]}');
  }

  // Jusqu'où chaque guide a des programmes : un match plus tard ne peut pas
  // y être trouvé (ce n'est pas une erreur de recherche).
  final ends = <String, DateTime>{};
  for (final g in guides) {
    if (g.programmes.isEmpty) continue;
    ends[g.name] = g.programmes
        .map((p) => p.startUtc)
        .reduce((a, b) => a.isAfter(b) ? a : b);
    stdout.writeln('    ${g.name} : programmes jusqu\'au '
        '${_day(ends[g.name]!)} UTC');
  }
  final lastEnd = ends.values.fold<DateTime?>(
      null, (a, b) => a == null || b.isAfter(a) ? b : a);
  stdout.writeln('    Matchs sans chaîne (noms ESPN) :');
  for (final f in fixtures..sort((a, b) => a.kickoffUtc.compareTo(b.kickoffUtc))) {
    if (channels.containsKey(f.id)) continue;
    final beyond = lastEnd != null && f.kickoffUtc.isAfter(lastEnd)
        ? '  (après la fin des guides)'
        : '';
    stdout.writeln('      ${_day(f.kickoffUtc)}  ${f.league.padRight(16)} '
        '${f.home} - ${f.away}$beyond');
  }

  // Diagnostic : `--debug marseille` montre, pour chaque match de cette
  // équipe, la chaîne retenue, ce que chaque guide a trouvé, et tous les
  // programmes des chaînes de sport autour du coup d'envoi.
  final debugIndex = args.indexOf('--debug');
  if (debugIndex >= 0 && debugIndex + 1 < args.length) {
    _debugTeam(normalize(args[debugIndex + 1]), fixtures, results, channels);
  }
  final json = {
    'generatedAt': now.toIso8601String(),
    'source': guides.map((g) => g.name).join(' + '),
    // 3 chaînes au plus : la v1 de l'app (build 6) les affiche toutes dans
    // l'agenda. La liste complète (jusqu'à 5, la plus probable en premier)
    // est dans `channelsAll`, seulement pour les matchs qui en ont plus de 3.
    'channels': {
      for (final e in channels.entries) e.key: e.value.take(3).toList(),
    },
    'channelsAll': {
      for (final e in channels.entries)
        if (e.value.length > 3) e.key: e.value,
    },
    // Détails des matchs diffusés : secours de l'app si ESPN ne répond plus.
    'matches': buildMatches(fixtures, channels),
  };
  File(out)
    ..createSync(recursive: true)
    ..writeAsStringSync(const JsonEncoder.withIndent(' ').convert(json));
  stdout.writeln(
      '    ${channels.length}/${fixtures.length} matchs avec leur chaîne → $out '
      '(${File(out).lengthSync()} octets)');
}

/// Lecture en flux du XMLTV : on ne garde que le titre, le sous-titre et
/// le début de la description des programmes des chaînes de sport.
List<TvProgramme> _parseProgrammes(String xmlText, {required DateTime from}) {
  final sport = RegExp(
      r'bein|canal|ligue 1|dazn|eurosport|quipe|m6|w9|tf1|tmc|france [2-4]|rmc|prime|amazon', // « quipe » : L'Équipe (É accentué)
      caseSensitive: false);
  final channelNames = <String, String>{};
  final programmes = <TvProgramme>[];

  String? element, channelId, progChannel, progStart;
  final text = <String, StringBuffer>{};

  for (final event in parseEvents(xmlText)) {
    if (event is XmlStartElementEvent) {
      element = event.name;
      String? attr(String name) => event.attributes
          .where((a) => a.name == name)
          .map((a) => a.value)
          .firstOrNull;
      if (event.name == 'channel') channelId = attr('id');
      if (event.name == 'programme') {
        progChannel = attr('channel');
        progStart = attr('start');
        text.clear();
      }
    } else if (event is XmlTextEvent || event is XmlCDATAEvent) {
      final value =
          event is XmlTextEvent ? event.value : (event as XmlCDATAEvent).value;
      if (element == 'display-name' && channelId != null) {
        channelNames.putIfAbsent(channelId, () => value.trim());
      } else if (progChannel != null &&
          (element == 'title' || element == 'sub-title' || element == 'desc')) {
        text.putIfAbsent(element!, StringBuffer.new).write(value);
      }
    } else if (event is XmlEndElementEvent) {
      if (event.name == 'channel') channelId = null;
      if (event.name == 'programme') {
        final name = channelNames[progChannel] ?? '';
        final start = _parseXmltvDate(progStart ?? '');
        if (start != null && !start.isBefore(from) && sport.hasMatch(name)) {
          final desc = text['desc']?.toString() ?? '';
          programmes.add(TvProgramme(
            channel: name,
            startUtc: start,
            title: text['title']?.toString() ?? '',
            subTitle: text['sub-title']?.toString() ?? '',
            description: desc.length > 300 ? desc.substring(0, 300) : desc,
          ));
        }
        progChannel = null;
      }
      element = null;
    }
  }
  return programmes;
}

/// « 2026-11-28 16:15 » (UTC).
String _day(DateTime d) =>
    d.toUtc().toIso8601String().substring(0, 16).replaceFirst('T', ' ');

void _debugTeam(String team, List<FixtureRef> fixtures,
    List<GuideResult> guides, Map<String, List<String>> channels) {
  final mine = fixtures.where((f) =>
      normalize(f.home).contains(team) || normalize(f.away).contains(team));
  if (mine.isEmpty) stdout.writeln('\n[debug] aucun match pour « $team »');
  for (final f in mine) {
    stdout.writeln('\n[debug] ${f.home} - ${f.away} (${f.league}), '
        'coup d\'envoi ${f.kickoffUtc.toIso8601String()} UTC');
    stdout.writeln('[debug] chaîne retenue : '
        '${channels[f.id] ?? 'introuvable → table des droits'}');
    for (final g in guides) {
      stdout.writeln('[debug]   ${g.name.padRight(16)} a trouvé : '
          '${g.channels[f.id] ?? '—'}');
    }
    for (final g in guides) {
      // Seulement les chaînes où l'on cherche vraiment les matchs.
      final around = g.programmes.where((p) {
        final diff = p.startUtc.difference(f.kickoffUtc).inMinutes;
        return diff >= -90 && diff <= 30 && isSportChannel(p.channel);
      }).toList()
        ..sort((a, b) => a.channel.compareTo(b.channel));
      stdout.writeln('[debug] programmes ${g.name} autour du coup d\'envoi :');
      for (final p in around) {
        final diff = p.startUtc.difference(f.kickoffUtc).inMinutes;
        final desc = p.description.length > 80
            ? '${p.description.substring(0, 80)}…'
            : p.description;
        stdout.writeln('    ${p.channel.padRight(28)} ${diff >= 0 ? '+' : ''}'
            '$diff min | ${p.title} | ${p.subTitle} | $desc');
      }
    }
  }
}

/// « 20261108143000 +0100 » → instant UTC.
DateTime? _parseXmltvDate(String s) {
  final m =
      RegExp(r'^(\d{4})(\d\d)(\d\d)(\d\d)(\d\d)(\d\d)?\s*([+-])(\d\d)(\d\d)')
          .firstMatch(s);
  if (m == null) return null;
  int g(int i) => int.parse(m.group(i) ?? '0');
  final local = DateTime.utc(g(1), g(2), g(3), g(4), g(5), g(6));
  final offset = Duration(hours: g(8), minutes: g(9));
  return m.group(7) == '+' ? local.subtract(offset) : local.add(offset);
}
