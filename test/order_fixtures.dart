import 'dart:async';
import 'package:devlynq_pos/core/api.dart';
import 'package:devlynq_pos/core/app_state.dart';
import 'package:devlynq_pos/core/models.dart';

final sampleOrder = <String, dynamic>{
  'id': 1,
  'code': 'PREVIEW-001',
  'title': 'Table by the window',
  'customer': 'Walk-in',
  'author': 'Studio cashier',
  'type': 'takeaway',
  'payment_status': 'partially_paid',
  'status_label': 'Partially paid',
  'created_at': '2026-12-11T15:25:00',
  'paid_at': null,
  'total': 20.0,
  'subtotal': 20.0,
  'tendered': 10.0,
  'due': 10.0,
  'shipping': 0.0,
  'can_edit': true,
  'edit_count': 0,
  'support_instalments': true,
  'abilities': {
    'refund': true,
    'create_instalment': true,
    'update_instalment': true,
    'delete_instalment': true,
  },
  'products': [
    {
      'id': 11,
      'name': 'Beef nachos',
      'quantity': 2.0,
      'unit': 'Each',
      'unit_price': 10.0,
      'total': 20.0,
    },
  ],
  'payments': [
    {
      'id': 21,
      'identifier': 'cash-payment',
      'label': 'Cash',
      'value': 10.0,
      'created_at': '2026-12-11T15:30:00',
    },
  ],
  'refunds': [],
  'instalments': [
    {'id': 31, 'date': '2026-12-12', 'amount': 10.0, 'paid': false},
  ],
};

class FixtureAppController extends AppController {
  @override
  AppState build() => const AppState(
    ready: true,
    session: Session(
      userId: 1,
      username: 'preview',
      displayName: 'Preview',
      roles: [],
      permissions: {
        'devlynq.make-payment.orders',
        'devlynq.refund.orders',
        'devlynq.create.orders-instalments',
        'devlynq.update.orders-instalments',
        'devlynq.delete.orders-instalments',
      },
      modules: [
        AppModule(
          key: 'pos',
          group: 'Sale',
          label: 'POS',
          icon: '',
          type: 'native',
        ),
      ],
    ),
  );
}

class FixtureOrderApi extends Api {
  FixtureOrderApi() : super('https://example.test');
  final calls = <({String method, String path, Object? data})>[];
  final queries = <Map<String, dynamic>>[];
  final pendingLists = <Completer<Map<String, dynamic>>>[];
  bool deferLists = false;
  bool failWrites = false;

  @override
  Future<T> get<T>(String path, {Map<String, dynamic>? query}) async {
    if (path == 'orders') {
      queries.add({...?query});
      if (deferLists) {
        final pending = Completer<Map<String, dynamic>>();
        pendingLists.add(pending);
        return await pending.future as T;
      }
      return {
            'data': [sampleOrder],
            'total': 1,
            'current_page': 1,
            'last_page': 1,
          }
          as T;
    }
    if (path.endsWith('/history')) return <Map<String, dynamic>>[] as T;
    if (path == 'payment-types') {
      return [
            {
              'identifier': 'cash-payment',
              'label': 'Cash',
              'customer_account': false,
            },
          ]
          as T;
    }
    return Map<String, dynamic>.from(sampleOrder) as T;
  }

  Future<T> _write<T>(String method, String path, Object? data) async {
    calls.add((method: method, path: path, data: data));
    if (failWrites) throw ApiException('The store refused this change.');
    return <String, dynamic>{'status': 'success'} as T;
  }

  @override
  Future<T> post<T>(String path, [Object? data]) =>
      _write<T>('POST', path, data);
  @override
  Future<T> put<T>(String path, [Object? data]) => _write<T>('PUT', path, data);
  @override
  Future<T> delete<T>(String path) => _write<T>('DELETE', path, null);
}
