import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:inventrix/features/data_exchange/domain/entities/export_models.dart';
import 'package:inventrix/features/data_exchange/domain/services/data_file_gateway.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/schema/interchange_modules.dart';
import 'package:inventrix/features/data_exchange/interchange/presentation/bloc/interchange_cubit.dart';

import '../../../support/interchange_data.dart';
import '../../../support/interchange_fakes.dart';

final class _Gateway implements DataFileGateway {
  PickedFile? next;
  final List<String> delivered = [];
  final Map<String, Uint8List> files = {};

  @override
  Future<PickedFile?> pickImportFile() async => next;

  @override
  Future<bool> deliver({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    required bool share,
  }) async {
    delivered.add('$fileName|$mimeType|share=$share');
    files[fileName] = bytes;
    return true;
  }
}

void main() {
  test('load fills record counts for every module', () async {
    final store = FakeStore();
    seedMaster(store);
    final cubit = InterchangeCubit(
      service: serviceFor(store),
      files: _Gateway(),
    );
    expect(cubit.state.loading, isTrue);
    await cubit.load();
    expect(cubit.state.loading, isFalse);
    expect(cubit.state.counts['customers'], equals({'Customers': 1}));
    expect(cubit.state.counts['products']!['Products'], equals(2));
  });

  test('export delivers the complete file and reports it', () async {
    final store = FakeStore();
    seedMaster(store);
    final gateway = _Gateway();
    final cubit = InterchangeCubit(service: serviceFor(store), files: gateway);
    cubit.selectFormat(ExportFormat.csv);
    await cubit.export(interchangeModule('tax')!, share: true);
    expect(cubit.state.busy, isFalse);
    expect(
      gateway.delivered.single,
      contains('.zip|application/zip|share=true'),
    );
    expect(cubit.state.message, contains('Tax Configuration exported'));
  });

  test(
    'the last export time of a module is shown after exporting it',
    () async {
      final store = FakeStore();
      seedMaster(store);
      final cubit = InterchangeCubit(
        service: serviceFor(store),
        files: _Gateway(),
      );
      await cubit.load();
      expect(cubit.state.lastExports, isEmpty);
      await cubit.export(interchangeModule('customers')!, share: false);
      expect(cubit.state.lastExports.keys.toList(), equals(['customers']));
      await cubit.load();
      expect(cubit.state.lastExports['customers'], isNotNull);
    },
  );

  test('pick, review, confirm and finish an import', () async {
    final src = FakeStore();
    seedMaster(src);
    final bytes = (await serviceFor(src).export(
      interchangeModule('customers')!,
      ExportFormat.xlsx,
    )).valueOrNull!.bytes;
    final dst = FakeStore();
    final gateway = _Gateway()..next = PickedFile(name: 'c.xlsx', bytes: bytes);
    final cubit = InterchangeCubit(service: serviceFor(dst), files: gateway);
    await cubit.pickAndValidate();
    expect(cubit.state.view, equals(InterchangeView.importReview));
    expect(cubit.state.preview!.canImport, isTrue);
    await cubit.confirmImport();
    expect(cubit.state.view, equals(InterchangeView.importDone));
    expect(cubit.state.summary!.inserted, equals(1));
    expect(dst.table('customers'), hasLength(1));
    cubit.backToHome();
    expect(cubit.state.view, equals(InterchangeView.home));
    expect(cubit.state.prepared, isNull);
  });

  test('an invalid file shows errors and cannot be imported', () async {
    final gateway = _Gateway()
      ..next = PickedFile(
        name: 'x.xlsx',
        bytes: Uint8List.fromList(List.filled(40, 1)),
      );
    final dst = FakeStore();
    final cubit = InterchangeCubit(service: serviceFor(dst), files: gateway);
    await cubit.pickAndValidate();
    final bad = cubit.state.view == InterchangeView.importReview
        ? !cubit.state.preview!.canImport
        : cubit.state.error != null;
    expect(bad, isTrue);
    await cubit.confirmImport();
    expect(dst.tables.values.every((t) => t.isEmpty), isTrue);
  });

  test('the validation report is delivered as CSV', () async {
    final src = FakeStore();
    seedMaster(src);
    final bytes = (await serviceFor(src).export(
      interchangeModule('products')!,
      ExportFormat.xlsx,
    )).valueOrNull!.bytes;
    final gateway = _Gateway()..next = PickedFile(name: 'p.xlsx', bytes: bytes);
    final cubit = InterchangeCubit(
      service: serviceFor(FakeStore()),
      files: gateway,
    );
    await cubit.pickAndValidate();
    expect(
      cubit.state.preview!.canImport,
      isFalse,
    ); // tax prerequisites missing
    await cubit.saveReport();
    expect(
      gateway.delivered.single.startsWith('validation_report.csv|text/csv'),
      isTrue,
    );
    expect(
      String.fromCharCodes(gateway.files['validation_report.csv']!),
      contains('tax_categories'),
    );
  });
}
