// Quando o app estiver na Play Store, substitua pela URL real.
// Exemplo: 'https://play.google.com/store/apps/details?id=br.com.semantena'
const kPlayStoreUrl = '';

class ShareHelper {
  static String buildText({
    required String stationName,
    required String streamUrl,
    String? icyTitle,
  }) {
    final buffer = StringBuffer();

    if (icyTitle != null && icyTitle.isNotEmpty) {
      buffer.writeln('🎵 $icyTitle');
    }
    buffer.writeln('📻 $stationName');
    buffer.writeln();

    if (kPlayStoreUrl.isNotEmpty) {
      buffer.writeln('Ouça agora no SemAntena — rádio grátis, sem anúncios:');
      buffer.write(kPlayStoreUrl);
    } else {
      buffer.write('Em breve disponível no Google Play 🚀');
    }

    return buffer.toString();
  }
}
