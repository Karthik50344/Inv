import 'package:flutter_test/flutter_test.dart';
import 'package:inventrix/features/products/domain/usecases/assign_product_barcode.dart';
import 'package:inventrix/features/products/presentation/bloc/product_barcode_cubit.dart';

import '../../support/pos_fixture.dart';

void main() {
  test('assigns a barcode and reports problems as messages', () async {
    final f = PosFixture();
    final a = await f.addPosProduct(name: 'A', barcode: '11112222');
    final b = await f.addPosProduct(name: 'B');
    final cubit = ProductBarcodeCubit(
      AssignProductBarcode(
        products: f.products,
        audit: f.audit,
        transactions: f.posTx,
        ids: f.ids,
        clock: f.clock,
      ),
    );
    expect(await cubit.assign(b.id, '33334444'), isNull);
    expect(f.products.items[b.id]!.barcode, '33334444');
    expect(await cubit.assign(b.id, '11112222'), contains('already used'));
    expect(await cubit.assign(b.id, 'x'), isNotNull);
    expect(f.products.items[a.id]!.barcode, '11112222');
    expect(cubit.state, isFalse);
    await cubit.close();
  });
}
