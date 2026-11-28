// Liste des chaînes de sport à demander à l'outil iptv-org/epg pour le
// second guide TV (canalplus.com). Lit la liste officielle du projet et
// n'en garde que nos chaînes, avec un nom propre (« CANAL+LIVE 2 » →
// « Canal+ Live 2 ») : moins de requêtes, et des noms identiques à ceux de
// xmltvfr.fr dans tv_guide.json.
//
//   dart run bin/epg_channels.dart <canalplus.com_fr.channels.xml> <sortie>
import 'dart:io';

import 'package:eventsport_tvguide/cross.dart';

void main(List<String> args) {
  if (args.length != 2) {
    stderr.writeln('Usage : dart run bin/epg_channels.dart <entrée> <sortie>');
    exit(64);
  }
  final out = sportChannelsXml(File(args[0]).readAsStringSync());
  File(args[1]).writeAsStringSync(out.xml);
  stdout.writeln('${out.count} chaînes de sport → ${args[1]}');
}
