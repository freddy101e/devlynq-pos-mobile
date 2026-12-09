import 'dart:io';

/// Sends raw ESC/POS bytes to a network receipt printer (port 9100, "RAW" or
/// "JetDirect" printing). Throws a plain-language message when it can't.
Future<void> sendToNetworkPrinter(String host, int port, List<int> bytes) async {
  Socket? socket;
  try {
    socket = await Socket.connect(host, port, timeout: const Duration(seconds: 5));
    socket.add(bytes);
    await socket.flush();
  } on SocketException catch (error) {
    final code = error.osError?.errorCode;
    final refused = code == 111 || code == 10061 || code == 61;
    throw NetworkPrintException(refused
        ? 'The printer at $host:$port refused the connection. Check the port (usually 9100).'
        : 'Can\'t reach the printer at $host:$port. Check it is on, plugged into the network, and on the same network as this device.');
  } finally {
    await socket?.close();
    socket?.destroy();
  }
}

class NetworkPrintException implements Exception {
  NetworkPrintException(this.message);

  final String message;

  @override
  String toString() => message;
}
