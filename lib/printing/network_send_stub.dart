/// Browsers can't open raw network connections, so the web preview can't print.
Future<void> sendToNetworkPrinter(String host, int port, List<int> bytes) async {
  throw NetworkPrintException('Network printing works in the phone app, not in a browser.');
}

class NetworkPrintException implements Exception {
  NetworkPrintException(this.message);

  final String message;

  @override
  String toString() => message;
}
